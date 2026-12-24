import {
  audit,
  check,
  date,
  DAY,
  hasClass,
  id,
  local,
  permit,
  resultStatus,
  schedule,
  session,
  summary,
  text,
  version,
  correction,
} from "./domain.js";
const attendance = (root, day) =>
  root.collection("days").doc(day.replaceAll("-", "")).collection("entries");
const publicRow = ({ at, actor, outBy, ...r }) => r;
export async function record(ctx, b, manual) {
  const { tx, root, s, now, today, user, m } = ctx;
  let day = today,
    nis,
    receipt;
  if (manual) {
    permit(m.role === "admin" || (m.role === "teacher" && m.correct));
    day = date(b.day);
    nis = id(b.nis);
  } else {
    permit(
      ["gate", "admin"].includes(m.role) || (m.role === "teacher" && m.scan),
    );
    check(
      ["arrival", "departure"].includes(b.mode) &&
        /^[a-f0-9]{48}$/.test(b.token),
      "Kartu tidak dikenal.",
    );
    const card = (
      await tx.get(root.collection("cards").doc(id(b.token)))
    ).data();
    check(card?.active, "Kartu tidak berlaku di sekolah ini.");
    nis = card.nis;
    receipt = root.collection("receipts").doc(user.uid + "_" + id(b.request));
  }
  const ref = attendance(root, day).doc(nis);
  const [p, old, retry] = (
    await tx.getAll(
      root.collection("students").doc(nis),
      ref,
      ...(receipt ? [receipt] : []),
    )
  ).map((d) => d.data());
  check(p, "Siswa tidak ditemukan.");
  if (!manual)
    check(p.active && p.token === b.token, "Siswa atau kartu tidak aktif.");
  const c = schedule(s, day),
    state = session(s, day, now);
  if (retry) {
    permit(
      retry.nis === nis && retry.mode === b.mode && hasClass(m, retry.row),
    );
    return { duplicate: true, row: retry.row };
  }
  const base = summary(p, day, s, now, old);
  check(
    base && state.academic && day <= today,
    "Di luar kalender atau masa belajar siswa.",
  );
  permit(hasClass(m, base));
  check(version(p.history, day)?.active, "Siswa tidak aktif.");
  if (!manual)
    check(today === b.day, "Tanggal berganti. Buka kembali pemindai.");
  if (!manual && old?.[b.mode]) {
    tx.create(receipt, { nis, mode: b.mode, row: publicRow(old) });
    return { duplicate: true, row: publicRow(old) };
  }
  check(s.until > now, "Langganan berakhir. Hubungi admin untuk perpanjangan.");
  let next = { ...base, rev: base.rev + 1, at: now },
    reason = "",
    action;
  if (manual) {
    reason = text(b.reason, 400);
    check(b.rev === base.rev, "Data berubah. Muat ulang sebelum mengoreksi.");
    if (b.status === "Pulang saja") permit(m.role === "admin");
    const patch = correction(b, c, now, day);
    if (patch.status === "Kosong")
      patch.status = state.closed ? "Alpa" : "Menunggu";
    next = {
      ...next,
      ...patch,
      actor: user.uid,
      outBy: patch.departure ? user.uid : null,
    };
    action = "Koreksi absensi";
  } else {
    const { minute, time } = local(now, c.zone);
    if (b.mode === "arrival") {
      check(state.open, "Sesi masuk ditutup.");
      check(
        !old || old.status === "Menunggu",
        "Ada pengecualian. Hubungi admin.",
      );
      next = {
        ...next,
        arrival: time,
        status: resultStatus(minute, c),
        actor: user.uid,
      };
      action = "Masuk";
    } else {
      check(old?.arrival, "Belum masuk. Minta koreksi admin.");
      check(state.checkout && time >= old.arrival, "Belum waktunya pulang.");
      next = { ...next, departure: time, outBy: user.uid };
      action = "Pulang";
    }
    tx.create(receipt, { nis, mode: b.mode, row: publicRow(next) });
  }

  tx.set(ref, next);
  const key = day + "_" + p.studentId;
  audit(tx, root, user.uid, now, action, key, old, next, reason);
  // Events are immutable. A manual amendment never overwrites the original scan.
  const event = root.collection("events").doc(key + "_" + next.rev);
  tx.create(event, {
    day,
    nis,
    actor: user.uid,
    at: now,
    action,
    reason,
    row: next,
  });
  for (const mode of ["arrival", "departure"]) {
    if (!next[mode] || old?.[mode] === next[mode]) continue;
    const job = root.collection("outbox").doc(event.id + "_" + mode);
    const recipients = p.guardians ?? [];
    tx.create(job, {
      nis,
      day,
      at: now,
      mode,
      late: next.status === "Terlambat" && mode === "arrival",
      recipients,
      attempts: 0,
      state: recipients.length ? "queued" : "unlinked",
      due: recipients.length ? now : null,
    });
  }
  return { row: publicRow(next), duplicate: false };
}

export async function report(ctx, b) {
  const { tx, root, s, now, today, user, m } = ctx;
  const start = date(b.from ?? today),
    end = date(b.to ?? today);
  const count = 1 + (Date.parse(end) - Date.parse(start)) / DAY;
  check(
    count >= 1 && count <= 31 && end <= today,
    "Pilih rentang 1–31 hari sampai hari ini.",
  );
  const guardian = m.role === "guardian",
    gate = m.role === "gate";
  if (guardian && b.nis) permit(m.children.includes(b.nis));
  if (gate) permit(count === 1 && !b.nis);
  const ids = b.nis ? [id(b.nis)] : guardian ? m.children : null;
  const pupils = root.collection("students");
  const docs = gate
    ? []
    : ids
      ? ids.length
        ? await tx.getAll(...ids.map((n) => pupils.doc(n)))
        : []
      : (await tx.get(pupils)).docs;
  const people = docs.map((d) => d.data()).filter(Boolean);
  let rows = [];
  const days = Array.from(
    { length: count },
    (_, i) => local(Date.parse(start) + DAY * i, 0).day,
  );
  const results = await Promise.all(
    days.map(async (day) => {
      const entries = attendance(root, day);
      const list = ids
        ? ids.length
          ? await tx.getAll(...ids.map((n) => entries.doc(n)))
          : []
        : (await tx.get(entries)).docs;
      const data = new Map(
        list.filter((d) => d.exists).map((d) => [d.id, d.data()]),
      );
      if (gate)
        return [...data.values()]
          .filter((r) => r.actor === user.uid || r.outBy === user.uid)
          .map(publicRow);
      return people
        .map((p) => {
          const e = data.get(p.nis);
          if (e?.status === "Menunggu" && session(s, day, now).closed)
            e.status = "Alpa";
          const row = summary(p, day, s, now, e);
          if (!row || !hasClass(m, row)) return null;
          return publicRow(row);
        })
        .filter(Boolean);
    }),
  );
  rows = results.flat();
  if (b.group) rows = rows.filter((r) => r.group === b.group);
  if (b.nis && m.role === "teacher" && !rows.length)
    permit(people.some((p) => hasClass(m, p)));
  rows.sort(
    (a, b) =>
      b.day.localeCompare(a.day) ||
      (b.departure || b.arrival).localeCompare(a.departure || a.arrival) ||
      a.nis.localeCompare(b.nis),
  );
  const roster = people
    .map((p) => version(p.history, end))
    .filter(
      (p) =>
        p?.active &&
        p.year === schedule(s, end)?.year &&
        hasClass(m, p) &&
        (!b.group || p.group === b.group),
    );
  const children = guardian
    ? people.map((p) => ({ name: p.name, nis: p.nis, group: p.group }))
    : [];
  return {
    rows,
    children,
    session: session(s, start, now),
    active: roster.length,
  };
}
