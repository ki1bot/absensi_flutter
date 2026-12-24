import {
  audit,
  check,
  date,
  DAY,
  id,
  local,
  minute,
  permit,
  safeStudent,
  schedule,
  student,
  text,
  token,
  validateSchedule,
  version,
} from "./domain.js";
import { invite, rights } from "./accounts.js";

export async function enroll(ctx, b, editing) {
  const { s, tx, root, user, now, today } = ctx;
  const rows = b.rows;
  check(
    Array.isArray(rows) &&
      rows.length > 0 &&
      rows.length <= (editing ? 1 : 150),
    "Jumlah baris tidak sesuai.",
  );
  const year = schedule(s, today).year;
  check(year && year === b.year, "Periksa tahun ajaran aktif.");
  const input = rows.map(student);
  check(new Set(input.map((p) => p.nis)).size === input.length, "NIS ganda.");
  const old = await tx.getAll(
    ...input.map((p) => root.collection("students").doc(p.nis)),
  );
  let created = 0;
  for (const [i, p] of input.entries()) {
    const existing = old[i].data();
    check(
      s.rooms.some((r) => r.year === year && r.active && r.group === p.group),
      "Kelas belum aktif untuk NIS " + p.nis,
    );
    if (editing) {
      check(
        existing && existing.rev === b.rev && typeof b.active === "boolean",
        "Siswa berubah. Muat ulang data.",
      );
    } else if (existing) {
      check(
        !b.single &&
          ["name", "group", "parent", "nisn"].every(
            (k) => (existing[k] ?? "") === p[k],
          ) &&
          existing.year === year &&
          existing.active &&
          existing.token,
        "NIS sudah digunakan atau kartu nonaktif. Periksa " + p.nis,
      );
      continue;
    }
    const active = editing ? b.active : true;
    const enrollment = {
      name: p.name,
      group: p.group,
      year,
      active,
      from: today,
    };
    const history = [
      ...(existing?.history ?? []).filter((h) => h.from < today),
      enrollment,
    ];
    const next = {
      ...p,
      year,
      active,
      history,
      guardians: existing?.guardians ?? [],
      studentId: existing?.studentId ?? token(),
      token: existing ? existing.token : token(),
      rev: (existing?.rev ?? 0) + 1,
    };
    if (!existing) {
      tx.create(root.collection("cards").doc(next.token), {
        nis: p.nis,
        active: true,
      });
      created++;
    }
    if (!active && next.token) {
      tx.update(root.collection("cards").doc(next.token), { active: false });
      next.token = null;
    }
    tx.set(old[i].ref, next);
    audit(
      tx,
      root,
      user.uid,
      now,
      editing ? "Ubah siswa" : "Tambah siswa",
      p.nis,
      existing ? safeStudent(existing) : null,
      safeStudent(next),
    );
  }
  if (!editing && !b.single)
    audit(tx, root, user.uid, now, "Impor siswa", year, null, {
      rows: rows.length,
      created,
    });
  return { created };
}
export async function administer(ctx, op, b) {
  const { db, tx, root, s, user, now, today } = ctx;
  const log = (action, target, before, after, reason) =>
    audit(tx, root, user.uid, now, action, target, before, after, reason);
  const locked = async () =>
    s.closed === today ||
    !(
      await tx.get(
        root
          .collection("days")
          .doc(today.replaceAll("-", ""))
          .collection("entries")
          .limit(1),
      )
    ).empty;
  switch (op) {
    case "import":
    case "edit":
      return enroll(ctx, b, op === "edit");
    case "card": {
      const ref = root.collection("students").doc(id(b.nis)),
        p = (await tx.get(ref)).data();
      check(
        p?.active && ["replace", "revoke"].includes(b.kind),
        "Siswa tidak aktif.",
      );
      check(p.rev === b.rev, "Data berubah. Muat ulang terlebih dahulu.");
      if (p.token)
        tx.update(root.collection("cards").doc(p.token), { active: false });
      const value = b.kind === "replace" ? token() : null;
      if (value)
        tx.create(root.collection("cards").doc(value), {
          active: true,
          nis: p.nis,
        });
      tx.update(ref, { token: value, rev: p.rev + 1 });
      log(value ? "Terbitkan kartu" : "Cabut kartu", p.nis, !!p.token, !!value);
      break;
    }
    case "settings":
    case "year": {
      const from = (await locked())
        ? local(Date.parse(today) + DAY, 0).day
        : today;
      const old = s.schedules.at(-1);
      let next,
        patch = {};
      if (op === "year") {
        const n = b.start;
        check(
          Number.isInteger(n) && n >= 2000 && n <= 2098,
          "Tahun awal tidak valid.",
        );
        const year = n + "-" + (n + 1);
        next = { ...old, year, from };
        patch.years = [...new Set([...s.years, year])];
      } else {
        const { zone, start, end, close, grace, weekdays } = b;
        check(
          [7, 8, 9].includes(zone) && local(now, zone).day === today,
          "Ganti zona saat tanggal di kedua wilayah sama.",
        );
        next = validateSchedule({
          zone,
          start,
          end,
          close,
          grace,
          weekdays,
          year: old.year,
          from,
        });
        patch.name = text(b.name);
        patch.operator = text(b.operator);
      }
      patch.schedules = [...s.schedules.filter((c) => c.from < from), next];
      tx.update(root, patch);
      log(
        "Pengaturan sekolah",
        from,
        { name: s.name, ...old },
        { name: patch.name ?? s.name, ...next },
      );
      return { from };
    }
    case "close":
      tx.update(root, { closed: today });
      log("Tutup sesi", today, null, true);
      break;
    case "holiday": {
      const day = date(b.day);
      check(
        day > today || (day === today && !(await locked())),
        "Kalender tanggal ini sudah terkunci.",
      );
      const holidays = s.holidays.filter((h) => h.day !== day);
      if (!b.remove) holidays.push({ day, name: text(b.name) });
      tx.update(root, { holidays });
      log(
        "Hari libur",
        day,
        s.holidays.find((h) => h.day === day) ?? null,
        b.remove ? null : b.name,
      );
      break;
    }
    case "room": {
      const group = id(b.group).toUpperCase(),
        year = id(b.year);
      check(
        s.years.includes(year) &&
          group.length <= 32 &&
          typeof b.active === "boolean",
      );
      const matches = (r) => r.group === group && r.year === year;
      const old = s.rooms.find(matches);

      if (!b.active) {
        const assigned = await tx.get(
          root.collection("students").where("group", "==", group),
        );
        check(
          !assigned.docs.some((d) => d.data().year === year && d.data().active),
          "Pindahkan siswa aktif terlebih dahulu.",
        );
      }
      const room = { group, year, name: text(b.name), active: b.active };
      tx.update(root, { rooms: [...s.rooms.filter((r) => !matches(r)), room] });
      log("Kelas", group, old, room);
      break;
    }
    case "members":
      return {
        items: (await tx.get(root.collection("members"))).docs.map((d) => ({
          id: d.id,
          ...d.data(),
          owner: s.owner === d.id,
        })),
      };
    case "invite": {
      if (b.role === "guardian")
        check(
          (await tx.get(root.collection("students").doc(id(b.nis)))).data()
            ?.active,
          "Siswa tidak aktif.",
        );
      return invite(ctx, b);
    }
    case "cancelInvite": {
      const ref = db.collection("invitations").doc(id(b.id));
      const inv = (await tx.get(ref)).data();
      permit(inv?.school === root.id && !inv.used);
      tx.update(ref, { used: true });
      log("Batalkan undangan", ref.id, null, true);
      break;
    }
    case "invitations":
      return {
        items: (
          await tx.get(
            db.collection("invitations").where("school", "==", root.id),
          )
        ).docs
          .filter((d) => !d.data().used && d.data().until > now)
          .map((d) => ({ id: d.id, name: d.data().name, role: d.data().role })),
      };
    case "member": {
      const ref = root.collection("members").doc(id(b.uid));
      const old = (await tx.get(ref)).data();
      permit(old && ref.id !== s.owner && ref.id !== user.uid);
      const next = { ...old, changed: now };
      if (b.unlink) {
        permit(old.role === "guardian" && old.children.includes(b.unlink));
        const child = root.collection("students").doc(id(b.unlink));
        const p = (await tx.get(child)).data();
        next.children = old.children.filter((n) => n !== b.unlink);
        tx.update(child, {
          guardians: p.guardians.filter((u) => u !== ref.id),
        });
      } else if (b.role) {
        permit(old.role !== "guardian" && b.role !== "guardian");
        Object.assign(next, rights(b, s));
      } else {
        check(typeof b.active === "boolean");
        next.active = b.active;
      }
      tx.set(ref, next);
      log("Akses anggota", ref.id, old, next);
      break;
    }
    case "buy": {
      const ref = db.collection("payments").doc();
      check(!s.pending, "Ada pengajuan yang masih diperiksa.");
      const payment = {
        school: root.id,
        name: s.name,
        amount: 25000,
        at: now,
        reference: text(b.reference),
        status: "Menunggu",
        by: user.uid,
      };
      tx.create(ref, payment);
      tx.update(root, { pending: ref.id });
      log("Ajukan pembayaran", ref.id, null, payment);
      break;
    }
    case "payments":
      return {
        instructions:
          process.env.PAYMENT_INFO ||
          "Hubungi pengelola layanan untuk instruksi transfer dan simpan nomor referensi.",
        items: (
          await tx.get(db.collection("payments").where("school", "==", root.id))
        ).docs
          .map((d) => d.data())
          .sort((a, b) => b.at - a.at),
      };
    case "audit":
      return {
        items: (
          await tx.get(
            root.collection("audit").orderBy("at", "desc").limit(200),
          )
        ).docs.map((d) => d.data()),
      };
    default:
      check(false, "Operasi tidak dikenal.");
  }
  return {};
}
