import assert from "node:assert/strict";
import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { execute } from "../service.js";
import { token } from "../domain.js";
assert.equal(process.env.GCLOUD_PROJECT, "demo-absensi");
assert.equal(process.env.FIRESTORE_EMULATOR_HOST, "127.0.0.1:8080");
initializeApp();
const db = getFirestore();
const school = token(),
  user = { uid: school, email_verified: true },
  day = "2026-12-21",
  now = Date.parse(day + "T06:45:00+07:00");
const run = (op, b = {}, account = user) =>
  execute({ db, user: account, now }, op, { school, ...b });
await run("found", {
  name: "Sekolah Uji",
  operator: "Admin",
  agreed: true,
  start: 420,
});
await run("year", { start: 2026 });
const year = "2026-2027";
await run("room", { group: "8A", name: "Kelas 8A", year, active: true });
const start = performance.now();
for (let batch = 0; batch < 8; batch++) {
  const rows = Array.from({ length: 125 }, (_, i) => ({
    nis: String(batch * 125 + i).padStart(4, "0"),
    name: "Siswa Uji " + i,
    group: "8A",
  }));
  assert.equal((await run("import", { year, rows })).created, 125);
}
const importMs = Math.round(performance.now() - start);
const first = await run("students"),
  second = await run("students", { cursor: first.cursor });
assert.equal(first.items.length + second.items.length, 1000);
const accounts = Array.from({ length: 100 }, () => ({
  uid: token(),
  email_verified: true,
}));
const batch = db.batch();
for (const a of accounts)
  batch.create(db.doc("schools/" + school + "/members/" + a.uid), {
    role: "gate",
    active: true,
  });
await batch.commit();
const durations = await Promise.all(
  accounts.map(async (a, i) => {
    const start = performance.now();
    const result = await run(
      "scan",
      { day, mode: "arrival", request: token(), token: first.items[i].token },
      a,
    );
    assert.equal(result.duplicate, false);
    return Math.round(performance.now() - start);
  }),
);
const dash = performance.now();
const { rows } = await run("report");
assert.equal(rows.filter((r) => r.arrival).length, 100);
console.log(
  JSON.stringify({
    importMs,
    scanP95Ms: durations.sort((a, b) => a - b)[94],
    reportMs: Math.round(performance.now() - dash),
    count: durations.length,
    rows: rows.length,
  }),
);
