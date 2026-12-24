import {
  audit,
  check,
  DAY,
  digest,
  email,
  id,
  initial,
  local,
  minute,
  permit,
  text,
  validateSchedule,
  token,
} from "./domain.js";

export async function throttle(db, key, limit, windowMs, now) {
  const ref = db
    .collection("limits")
    .doc(digest(key + ":" + Math.floor(now / windowMs)));
  await db.runTransaction(async (tx) => {
    const count = (await tx.get(ref)).data()?.count ?? 0;
    check(
      count < limit,
      "Terlalu banyak percobaan. Tunggu sebelum mencoba lagi.",
      429,
    );
    tx.set(ref, { count: count + 1, expires: new Date(now + windowMs * 2) });
  });
}
export async function createSchool(db, uid, data, now) {
  const root = db.collection("schools").doc(id(uid));
  const name = text(data.name),
    operator = text(data.operator),
    c = validateSchedule(initial(minute(data.start)));
  const from = local(now, c.zone).day;
  await db.runTransaction(async (tx) => {
    if ((await tx.get(root)).exists) return;
    tx.create(root, {
      name,
      operator,
      owner: uid,
      enabled: true,
      until: now + 7 * DAY,
      activated: now,
      paid: false,
      years: [],
      rooms: [],
      holidays: [],
      schedules: [{ ...c, from }],
    });
    tx.create(root.collection("members").doc(uid), {
      name: operator,
      role: "admin",
      active: true,
      children: [],
    });
    tx.set(db.doc("users/" + uid + "/schools/" + uid), { name });
    audit(tx, root, uid, now, "Aktivasi sekolah", uid, null, {
      until: now + 7 * DAY,
    });
  });
}
const badLink =
  "Tautan sudah digunakan, tidak valid, atau kedaluwarsa. Minta tautan baru.";
const linkTTL = 15 * 60 * 1000;

export async function account(
  { db, auth, mail, now, ip, activationHost },
  op,
  b,
) {
  await throttle(db, "ip:" + ip, 40, 600000, now);
  const links = db.collection("activationLinks");
  const requests = db.collection("activationRequests");
  if (op === "request") {
    const address = email(b.email);
    await throttle(db, "mail:" + address, 3, 600000, now);
    const { purpose } = b;
    check(["register", "school", "reset"].includes(purpose));
    let info = null;
    if (purpose === "school") {
      check(b.agreed === true, "Setujui ketentuan terlebih dahulu.");
      info = {
        name: text(b.name),
        operator: text(b.operator),
        start: minute(b.start),
      };
      validateSchedule(initial(info.start));
    }
    const user = await auth.getUserByEmail(address).catch((error) => {
      if (error.code !== "auth/user-not-found") throw error;
    });
    if ((purpose === "reset") !== !!user || user?.disabled) return {};

    check(
      /^[a-z0-9-]+\.(web\.app|invalid)$/.test(activationHost ?? ""),
      "Host aktivasi belum dikonfigurasi.",
      503,
    );
    const key = token();
    const ref = links.doc(digest(key));
    const latest = requests.doc(digest(address));
    const expires = new Date(now + linkTTL);
    await db.runTransaction(async (tx) => {
      const current = (await tx.get(latest)).data();
      check(
        !current?.busyUntil || current.busyUntil <= now,
        "Aktivasi sedang diproses. Coba lagi sebentar.",
        409,
      );
      tx.create(ref, {
        purpose,
        info,
        address,
        expires,
        uid: user?.uid ?? token(),
      });
      tx.set(latest, { hash: ref.id, expires });
    });
    const url = new URL("https://" + activationHost + "/account/complete");
    url.hash = key;
    await mail(
      address,
      purpose === "reset"
        ? "Pulihkan akun Absensi Siswa"
        : "Aktifkan akun Absensi Siswa",
      "Buka tautan ini di perangkat yang sudah memasang Absensi Siswa. Tautan berlaku 15 menit dan hanya dapat digunakan sekali.\n\n" +
        url.href +
        "\n\nAbaikan email ini jika Anda tidak mengajukan permintaan.",
    );
    return {};
  }

  check(typeof b.key === "string" && /^[a-f0-9]{48}$/.test(b.key), badLink);
  check(
    typeof b.password === "string" &&
      b.password.length >= 10 &&
      b.password.length <= 128,
    "Kata sandi harus 10–128 karakter.",
  );
  const ref = links.doc(digest(b.key));
  const attempt = token();
  const challenge = await db.runTransaction(async (tx) => {
    const record = (await tx.get(ref)).data();
    check(record && !record.used && record.expires.toMillis() > now, badLink);
    const latest = requests.doc(digest(record.address));
    const current = (await tx.get(latest)).data();
    check(current?.hash === ref.id, badLink);
    check(
      !current.busyUntil || current.busyUntil <= now,
      "Aktivasi sedang diproses. Coba lagi sebentar.",
      409,
    );
    // The lease outlasts the HTTPS function timeout.
    tx.update(latest, { attempt, busyUntil: now + 150000 });
    return record;
  });

  const { address, uid } = challenge;
  const latest = requests.doc(digest(address));
  const fields = { emailVerified: true, password: b.password };
  try {
    if (challenge.purpose === "reset") {
      const user = await auth.getUser(uid);
      permit(!user.disabled && user.email.toLowerCase() === address);
      await auth.updateUser(uid, fields);
      await auth.revokeRefreshTokens(uid);
    } else {
      const user = await auth.getUser(uid).catch((error) => {
        if (error.code !== "auth/user-not-found") throw error;
      });
      if (user) {
        // A prior attempt may have created Auth before it could commit the school.
        permit(!user.disabled && user.email.toLowerCase() === address);
        await auth.updateUser(uid, fields);
        await auth.revokeRefreshTokens(uid);
      } else {
        await auth.createUser({ ...fields, uid, email: address });
      }
      if (challenge.info) await createSchool(db, uid, challenge.info, now);
    }
    await db.runTransaction(async (tx) => {
      const current = (await tx.get(latest)).data();
      check(current?.attempt === attempt, badLink);
      tx.update(ref, { used: true });
      tx.delete(latest);
    });
    return { email: address };
  } catch (error) {
    await db.runTransaction(async (tx) => {
      if ((await tx.get(latest)).data()?.attempt === attempt) {
        tx.update(latest, { busyUntil: 0 });
      }
    });
    throw error;
  }
}
export async function memberships(db, user, now) {
  if (user.superAdmin === true)
    return {
      schools: [
        { id: "platform", name: "Administrasi platform", role: "super" },
      ],
    };
  const refs = await db.collection("users/" + id(user.uid) + "/schools").get();
  const schools = await Promise.all(
    refs.docs.map(async (doc) => {
      const r = db.doc("schools/" + doc.id);
      const [s, m] = (
        await db.getAll(r, r.collection("members").doc(user.uid))
      ).map((d) => d.data());
      return s?.enabled && m?.active
        ? {
            id: r.id,
            name: s.name,
            role: m.role,
            classes: m.classes ?? [],
            scan: m.scan === true,
            correct: m.correct === true,
          }
        : null;
    }),
  );
  return { schools: schools.filter(Boolean) };
}
export async function accept({ db, user, now }, b) {
  const ref = db.collection("invitations").doc(digest(text(b.code, 64)));
  return db.runTransaction(async (tx) => {
    const inv = (await tx.get(ref)).data();
    permit(
      inv && inv.email === email(user.email) && !inv.used && now < inv.until,
    );
    const root = db.doc("schools/" + inv.school),
      member = root.collection("members").doc(user.uid);
    const [s, m, issuer] = (
      await tx.getAll(root, member, root.collection("members").doc(inv.by))
    ).map((d) => d.data());
    permit(
      s?.enabled &&
        issuer?.active &&
        issuer.role === "admin" &&
        (!m ||
          (m.active &&
            m.role === inv.role &&
            inv.created > (m.changed ?? 0))) &&
        s.owner !== user.uid,
    );
    const children = new Set(m?.children ?? []);
    if (inv.role === "guardian") {
      const ref = root.collection("students").doc(inv.nis);
      const p = (await tx.get(ref)).data();
      check(p?.active, "Siswa tidak aktif.");
      children.add(inv.nis);
      tx.update(ref, {
        guardians: [...new Set([...(p.guardians ?? []), user.uid])],
      });
    }
    const next = {
      name: inv.name,
      role: inv.role,
      active: true,
      children: [...children],
      classes: inv.classes,
      scan: inv.scan,
      correct: inv.correct,
    };
    tx.set(member, next);
    tx.set(db.doc("users/" + user.uid + "/schools/" + root.id), {
      name: s.name,
    });
    tx.update(ref, { used: true });
    audit(tx, root, user.uid, now, "Terima undangan", user.uid, m, next);
    return {};
  });
}
export function rights(b, s) {
  check(["admin", "teacher", "principal", "gate", "guardian"].includes(b.role));
  const teacher = b.role === "teacher";
  const classes = teacher ? b.classes : [];
  check(
    Array.isArray(classes) &&
      (!teacher || classes.length) &&
      classes.every((c) => s.rooms.some((r) => r.year + "/" + r.group === c)),
    "Pilih kelas guru.",
  );
  return {
    role: b.role,
    classes,
    scan: teacher && b.scan === true,
    correct: teacher && b.correct === true,
  };
}
export function invite(ctx, b) {
  const { db, root, s, tx, user, now } = ctx;
  const code = token();
  const inv = {
    created: now,
    school: root.id,
    by: user.uid,
    name: text(b.name),
    email: email(b.email),
    ...rights(b, s),
    nis: b.role === "guardian" ? id(b.nis) : "",
    until: now + 2 * DAY,
    used: false,
  };
  const ref = db.collection("invitations").doc(digest(code));
  tx.create(ref, inv);
  audit(tx, root, user.uid, now, "Undang pengguna", ref.id, null, {
    role: inv.role,
    nis: inv.nis,
  });
  return { send: { address: inv.email, code } };
}
