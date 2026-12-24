import test from "node:test";
import assert from "node:assert/strict";
import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { getAuth } from "firebase-admin/auth";
import { execute } from "../service.js";
import {
  DAY,
  token,
  resultStatus,
  initial,
  session,
  local,
} from "../domain.js";
import { deliver, retryQueue } from "../notifications.js";
assert.equal(process.env.GCLOUD_PROJECT, "demo-absensi");
assert.equal(process.env.FIRESTORE_EMULATOR_HOST, "127.0.0.1:8080");
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, "127.0.0.1:9099");
initializeApp();
const db = getFirestore(),
  auth = getAuth();
const prefix = token().slice(0, 8);
const user = (name) => ({
  email_verified: true,
  uid: prefix + name,
  email: prefix + name + "@example.org",
});
const admin = user("admin"),
  parent = user("parent"),
  teacher = user("teacher"),
  gate = user("gate"),
  other = user("other"),
  superUser = { ...user("super"), superAdmin: true };
const school = admin.uid,
  root = db.collection("schools").doc(school);
let now = Date.parse("2026-12-21T06:45:00+07:00");
const day = "2026-12-21",
  year = "2026-2027";
let content;
const mail = async (to, subject, body) => {
  content = body;
};
const run = (u, op, b = {}) =>
  execute(
    {
      db,
      user: u,
      auth,
      mail,
      ip: prefix,
      now,
      activationHost: "demo-absensi.invalid",
    },
    op,
    { school, ...b },
  );
const call = (op, b) => run(admin, op, b);
const info = { name: "SMP Uji", operator: "Admin", start: 420, agreed: true };
const pupil = (i, group = "7A") => ({
  name: "Siswa " + i,
  group,
  nis: String(i).padStart(5, "0"),
});
const add = async (u, role, extra = {}) => {
  await call("invite", { role, name: "Pengguna", email: u.email, ...extra });
  const code = content.split("\n").at(-1);
  await assert.rejects(run(other, "accept", { code }));
  await run(u, "accept", { code });
  await assert.rejects(run(u, "accept", { code }));
};
const receivedLink = () => new URL(content.match(/https:\/\/[^\s]+/)[0]);

test("Email activation link, concurrency, expiry, trial and account recovery", async () => {
  const email = user("register").email;
  await run(null, "request", { ...info, email, purpose: "school" });
  const previous = receivedLink();
  assert.equal(previous.origin, "https://demo-absensi.invalid");
  assert.equal(previous.pathname, "/account/complete");
  assert.equal(previous.search, "");
  assert.match(previous.hash, /^#[a-f0-9]{48}$/);
  assert.ok(!previous.href.includes(email));
  await run(null, "request", { ...info, email, purpose: "school" });
  const key = receivedLink().hash.slice(1),
    password = token();
  await assert.rejects(
    run(null, "activate", { key: previous.hash.slice(1), password }),
    /Tautan/,
  );
  await assert.rejects(
    run(null, "activate", { key: token(), password }),
    /Tautan/,
  );
  await assert.rejects(
    run(null, "activate", { key, password: "short" }),
    /Kata sandi/,
  );
  const attempts = await Promise.allSettled([
    run(null, "activate", { key, password }),
    run(null, "activate", { key, password }),
  ]);
  assert.deepEqual(
    attempts.filter((a) => a.status === "fulfilled").map((a) => a.value),
    [{ email }],
  );
  await assert.rejects(run(null, "activate", { key, password }), /Tautan/);
  const account = await auth.getUserByEmail(email);
  assert.equal(account.emailVerified, true);
  const school = account.uid;
  assert.equal(
    (await run({ ...account, email_verified: true }, "home", { school })).until,
    now + 7 * DAY,
  );
  await run(null, "request", { email, purpose: "reset" });
  const reset = receivedLink().hash.slice(1);
  const updatedPassword = token();
  assert.deepEqual(
    await run(null, "activate", { key: reset, password: updatedPassword }),
    { email },
  );
  async function passwordSignIn(password) {
    const response = await fetch(
      "http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo",
      {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ email, password, returnSecureToken: true }),
      },
    );
    return response.ok;
  }
  assert.equal(await passwordSignIn(password), false);
  assert.equal(await passwordSignIn(updatedPassword), true);
  await run(null, "request", {
    email: user("expired").email,
    purpose: "register",
  });
  const expired = receivedLink().hash.slice(1);
  await assert.rejects(
    execute({ db, auth, mail, now: now + 900001, ip: prefix }, "activate", {
      key: expired,
      password,
    }),
    /kedaluwarsa/,
  );
});
test("Time boundary and local day", () => {
  const c = { ...initial(), grace: 5 };
  for (const [iso, status] of [
    ["07:05:59", "Tepat waktu"],
    ["07:06:00", "Terlambat"],
  ])
    assert.equal(
      resultStatus(local(Date.parse(day + "T" + iso + "+07:00"), 7).minute, c),
      status,
    );
  assert.equal(local(Date.parse("2026-12-21T16:00:00Z"), 8).day, "2026-12-22");
});
test("Tenant, scanner, roster, guardian authorization, corrections, payments and outbox", async (t) => {
  await call("found", info);
  await run(other, "found", info);
  await assert.rejects(run(other, "students"));
  await assert.rejects(run(superUser, "report"));
  await assert.rejects(call("platform"));
  await call("year", { start: 2026 });
  await call("settings", {
    ...info,
    zone: 7,
    grace: 5,
    close: 720,
    end: 870,
    weekdays: [1, 2, 3, 4, 5],
  });
  for (const group of ["7A", "7B"])
    await call("room", { year, name: group, group, active: true });
  await assert.rejects(call("import", { year, rows: [pupil(1, "8A")] }));
  const rows = Array.from({ length: 312 }, (_, i) =>
    pupil(i, i === 1 ? "7B" : "7A"),
  );
  for (let i = 0; i < 312; i += 100) {
    const chunk = rows.slice(i, i + 100);
    assert.equal(
      (await call("import", { year, rows: chunk })).created,
      chunk.length,
    );
    assert.equal((await call("import", { year, rows: chunk })).created, 0);
  }
  const items = (await call("students")).items;
  assert.equal(new Set(items.map((p) => p.studentId)).size, 312);
  assert.equal(new Set(items.map((p) => p.token)).size, 312);
  const [p, q, r] = items;
  await add(gate, "gate");
  await add(teacher, "teacher", { classes: [year + "/7A"], scan: true });
  await add(parent, "guardian", { nis: p.nis });
  await run(parent, "device", { token: prefix + "fcm" });
  assert.equal((await run(teacher, "students")).items.length, 311);
  await assert.rejects(run(parent, "report", { nis: q.nis }));
  await assert.rejects(run(gate, "students"));
  const scan = (
    u = gate,
    card = p.token,
    mode = "arrival",
    request = token(),
  ) => run(u, "scan", { token: card, mode, request, day });
  await assert.rejects(scan(teacher, q.token));
  await assert.rejects(scan(gate, p.token, "departure"));
  const request = token();
  const scans = await Promise.all([
    scan(gate, p.token, "arrival", request),
    scan(admin),
  ]);
  assert.equal(scans.filter((x) => !x.duplicate).length, 1);
  assert.equal(scans[0].row.status, "Tepat waktu");
  assert.equal((await scan(gate, p.token, "arrival", request)).duplicate, true);
  const jobs = await root.collection("outbox").get();
  assert.equal(jobs.size, 1);
  const ref = jobs.docs[0].ref;
  let sent = 0;
  await deliver(db, ref, now, async () => {
    throw Error("offline");
  });
  assert.equal((await ref.get()).data().state, "retry");
  await retryQueue(db, now + 61000, async () => {
    sent++;
    return "ok";
  });
  await deliver(db, ref, now + 200000, async () => {
    sent++;
  });
  assert.equal(sent, 1);
  const event = (await run(parent, "notifications")).items[0].id;
  assert.equal((await run(parent, "open", { event })).nis, p.nis);
  now += 35 * 60000;
  assert.equal((await scan(gate, q.token)).row.status, "Terlambat");
  assert.equal(
    (await call("report", { nis: r.nis })).rows[0].status,
    "Menunggu",
  );
  const manual = { nis: r.nis, day, status: "Sakit", rev: 0 };
  await assert.rejects(call("correct", manual));
  await call("correct", { ...manual, reason: "Surat" });
  await assert.rejects(call("correct", { ...manual, reason: "Versi lama" }));
  now += 8 * 3600000;
  const out = await Promise.all([
    scan(gate, p.token, "departure"),
    scan(admin, p.token, "departure"),
  ]);
  assert.equal(out.filter((x) => !x.duplicate).length, 1);
  assert.equal(out[0].row.arrival, "06:45:00");
  assert.equal((await call("report", { nis: r.nis })).rows[0].status, "Sakit");
  assert.equal(
    (await call("report", { nis: items[3].nis })).rows[0].status,
    "Alpa",
  );
  await call("member", { uid: parent.uid, unlink: p.nis });
  await assert.rejects(run(parent, "open", { event }));
  await assert.rejects(run(parent, "report", { nis: p.nis }));
  await retryQueue(db, now + 61000, async () => {
    sent++;
  });
  assert.equal(sent, 1);
  await call("holiday", { day: "2026-12-22", name: "Libur" });
  await call("card", { kind: "replace", nis: p.nis, rev: p.rev });
  await assert.rejects(scan(gate, p.token));
  await call("member", { uid: gate.uid, active: false });
  await assert.rejects(scan(gate, q.token));
  now += DAY;
  assert.equal((await call("report")).rows.length, 0);
  await call("edit", { rev: q.rev, active: true, rows: [pupil(1)], year });
  assert.equal(
    (await call("report", { from: day, to: day, nis: q.nis })).rows[0].group,
    "7B",
  );
  now += 6 * DAY - 8 * 3600000;
  await assert.rejects(scan(admin, q.token), /Tanggal berganti/);
  await assert.rejects(
    call("scan", {
      day: local(now, 7).day,
      token: q.token,
      mode: "arrival",
      request: token(),
    }),
    /Langganan/,
  );
  assert.equal((await call("report", { from: day, to: day })).rows.length, 312);
  await call("buy", { reference: "uji" });
  const payment = (await run(superUser, "pending")).items.find(
    (i) => i.school === school,
  ).id;
  const decision = { payment, reason: "Valid", approve: true };
  await run(superUser, "decide", decision);
  await assert.rejects(run(superUser, "decide", decision));
  assert.equal((await call("home")).remaining, 30);
  assert.ok(
    (await call("audit")).items.some((i) => i.action === "Koreksi absensi"),
  );
  await run(superUser, "toggle", { enabled: false, reason: "Uji" });
  await assert.rejects(call("report"));
});

test("Pilot migration is repeatable and preserves valid QR and historical entries", async () => {
  const { migrate } = await import("../migrate.js");
  const { Timestamp } = await import("firebase-admin/firestore");
  const owner = user("pilot"),
    school = owner.uid;
  const r = db.doc("schools/" + school);
  const card = token();
  await r.set({
    owner: school,
    name: "Pilot",
    operator: "Admin",
    minutes: 420,
  });
  await db
    .doc(r.path + "/members/" + school)
    .set({ name: "Admin", role: "admin", active: true });
  await db
    .doc(r.path + "/students/001")
    .set({ name: "Ayu", group: "7A", token: card, active: true });
  await db.doc(r.path + "/cards/" + card).set({ nis: "001", active: true });
  const at = Timestamp.fromDate(new Date("2026-12-21T06:45:00+07:00"));
  await db.doc(r.path + "/days/20261221/entries/001").set({
    at,
    cut: Timestamp.fromMillis(at.toMillis() + 900000),
    by: school,
    nis: "001",
    name: "Ayu",
    group: "7A",
  });
  const when = Date.parse("2026-12-22T06:00:00+07:00");
  assert.equal((await migrate(db, school, year, when)).entries, 1);
  assert.equal((await migrate(db, school, year, when, true)).applied, true);
  assert.equal(
    (await migrate(db, school, year, when, true)).alreadyMigrated,
    true,
  );
  const result = await run(owner, "report", { school, from: day, to: day });
  assert.equal(result.rows[0].arrival, "06:45:00");
  assert.equal((await run(owner, "students", { school })).items[0].token, card);
  assert.equal(
    (await db.doc(r.path + "/pilotEntries/20261221_001").get())
      .data()
      .at.toMillis(),
    at.toMillis(),
  );
});

test("Manual correction, changed schedule and early renewal", async () => {
  const u = user("school2"),
    school = u.uid;
  const request = (op, data = {}) => run(u, op, { school, ...data });
  await request("found", info);
  await request("year", { start: 2026 });
  await request("room", { year, name: "Tujuh", group: "7A", active: true });
  await request("import", { year, rows: [pupil(7), pupil(8)] });
  const day = (await request("home")).today;
  const base = { day, nis: pupil(7).nis, reason: "Kartu hilang", rev: 0 };
  await request("correct", { ...base, status: "Izin" });
  const fixed = await request("correct", {
    ...base,
    status: "Hadir",
    arrival: 400,
    rev: 1,
  });
  assert.equal(fixed.row.status, "Tepat waktu");
  const updated = await request("settings", {
    ...info,
    start: 360,
    zone: 7,
    end: 870,
    close: 720,
    grace: 10,
    weekdays: [1, 2, 3, 4, 5],
  });
  assert.ok(updated.from > day);
  assert.equal(
    (await request("report", { nis: base.nis })).rows[0].status,
    "Tepat waktu",
  );
  await request("close");
  assert.equal(
    (await request("report", { nis: pupil(8).nis })).rows[0].status,
    "Alpa",
  );
  await request("buy", { reference: "perpanjang" });
  const payment = (await run(superUser, "pending")).items.find(
    (i) => i.school === school,
  ).id;
  await run(superUser, "decide", {
    school,
    payment,
    reason: "Diperiksa",
    approve: true,
  });
  assert.equal((await request("home")).remaining, 37);
});
