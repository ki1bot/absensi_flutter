import assert from "node:assert/strict";
import test from "node:test";
import { initializeApp } from "firebase-admin/app";
import { getFirestore, Timestamp } from "firebase-admin/firestore";
import { migrate } from "../migrate.js";

assert.equal(process.env.GCLOUD_PROJECT, "demo-absensi");
assert.equal(process.env.FIRESTORE_EMULATOR_HOST, "127.0.0.1:8080");
const db = getFirestore(initializeApp());
const year = "2026-2027";
const startedAt = Date.parse("2026-12-21T06:00:00+07:00");
const nextDay = Date.parse("2026-12-22T06:00:00+07:00");

async function seed(school, entries, childNis) {
  const batch = db.batch();
  batch.set(school, { owner: "owner", name: "SMP Uji", minutes: 420 });
  batch.set(school.collection("members").doc("owner"), { role: "admin" });
  const guardian = school.collection("members").doc("guardian");
  batch.set(guardian, { role: "guardian" });
  batch.set(guardian.collection("children").doc(childNis), {});
  const at = Timestamp.fromDate(new Date("2026-12-18T06:45:00+07:00"));
  for (let i = 1; i <= entries; i++) {
    const nis = String(i).padStart(3, "0");
    const pupil = { name: "Siswa " + nis, group: "7A" };
    batch.set(school.collection("students").doc(nis), {
      ...pupil,
      active: true,
    });
    batch.set(school.collection("days/20261218/entries").doc(nis), {
      ...pupil,
      at,
      cut: Timestamp.fromMillis(at.toMillis() + 900000),
      by: "owner",
    });
  }
  await batch.commit();
}

test("Resume preserves dates, archives, student IDs and cumulative audit", async () => {
  const school = db.collection("schools").doc("pilot-resume-regression");
  const entries = 151;
  await seed(school, entries, "001");
  let commits = 0;
  const interrupted = new Proxy(db, {
    get(target, prop) {
      if (prop === "batch")
        return () => {
          const batch = db.batch();
          if (++commits === 2)
            batch.commit = async () => {
              throw new Error("Interupsi sebelum commit kedua");
            };
          return batch;
        };
      const value = target[prop];
      return typeof value === "function" ? value.bind(target) : value;
    },
  });
  await assert.rejects(
    migrate(interrupted, school.id, year, startedAt, true),
    /Interupsi sebelum commit kedua/,
  );
  const partial = await school.get();
  assert.equal(partial.data().schedules, undefined);
  assert.deepEqual(partial.data().pilotMigration, {
    year,
    from: "2026-12-21",
    batches: 1,
  });
  const archive = school.collection("pilotEntries");
  assert.equal((await archive.get()).size, 73);
  const student = school.collection("students").doc("001");
  const originalId = (await student.get()).data().studentId;
  assert.ok(originalId);

  assert.equal((await migrate(db, school.id, year, nextDay)).entries, entries);
  assert.ok((await school.get()).updateTime.isEqual(partial.updateTime));
  const result = await migrate(db, school.id, year, nextDay, true);
  assert.equal(result.entries, entries);
  assert.equal((await archive.get()).size, entries);
  const migrated = (await school.get()).data();
  assert.equal(migrated.pilotMigration, undefined);
  assert.equal(migrated.schedules[0].from, "2026-12-21");
  const pupil = (await student.get()).data();
  assert.equal(pupil.studentId, originalId);
  assert.equal(pupil.history[0].from, "2026-12-21");
  const audit = await school.collection("audit").get();
  assert.equal(audit.size, 1);
  assert.equal(audit.docs[0].data().after.entries, entries);
});

test("Orphan guardian links are rejected before dry run or apply writes", async () => {
  const school = db.collection("schools").doc("pilot-orphan-regression");
  await seed(school, 1, "999");
  const source = await school.get();
  for (const apply of [false, true]) {
    await assert.rejects(
      migrate(db, school.id, year, startedAt, apply),
      /Relasi wali merujuk ke siswa yang tidak ditemukan/,
    );
  }
  assert.ok((await school.get()).updateTime.isEqual(source.updateTime));
  assert.equal(
    (await school.collection("students").doc("001").get()).data().studentId,
    undefined,
  );
  assert.equal((await school.collection("pilotEntries").get()).size, 0);
});
