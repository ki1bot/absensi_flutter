import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

import {
  initializeTestEnvironment,
  assertFails,
  assertSucceeds,
} from "@firebase/rules-unit-testing";

import { doc, getDoc, setDoc, updateDoc, writeBatch } from "firebase/firestore";

const env = await initializeTestEnvironment({
  projectId: "demo-absensi",
  firestore: {
    rules: readFileSync("firestore.rules", "utf8"),
  },
});

const db = (uid) =>
  env
    .authenticatedContext(uid, {
      email_verified: true,
    })
    .firestore();

const admin = db("A");
const officer = db("gate");
const other = db("B");
const parent = db("guardian");

const p = (client, path) => doc(client, "schools/A/" + path);

const year = "2026-2027";

const student = {
  name: "Siswa uji",
  group: "7A",
  active: true,
  token: null,
};

try {
  await env.clearFirestore();

  await env.withSecurityRulesDisabled(async (ctx) => {
    const root = ctx.firestore();

    await setDoc(doc(root, "schools/A"), {
      name: "Sekolah A",
      operator: "Admin",
      owner: "A",
      zone: "Asia/Jakarta",
      minutes: 420,
    });

    for (const [uid, role] of [
      ["A", "admin"],
      ["gate", "gate"],
      ["guardian", "guardian"],
    ]) {
      await setDoc(p(root, "members/" + uid), {
        name: uid,
        role,
        active: true,
      });
    }

    await setDoc(p(root, "students/001"), student);

    await setDoc(doc(root, "schools/B/members/B"), {
      name: "B",
      role: "admin",
      active: true,
    });
  });

  const yearPath = "academicYears/" + year;

  const classPath = yearPath + "/classes/7A";

  await assertFails(
    setDoc(p(officer, yearPath), {
      start: 2026,
      end: 2027,
    }),
  );

  await assertSucceeds(
    setDoc(p(admin, yearPath), {
      start: 2026,
      end: 2027,
    }),
  );

  await assertSucceeds(
    setDoc(p(admin, classPath), {
      name: "Kelas 7A",
      active: true,
    }),
  );

  await assertSucceeds(
    setDoc(p(admin, "academic/settings"), {
      year,
      weekdays: [1, 2, 3, 4, 5],
    }),
  );

  await assertFails(getDoc(p(other, classPath)));

  await assertFails(getDoc(p(parent, classPath)));

  await assertFails(setDoc(p(admin, "students/002"), student));

  await assertFails(
    setDoc(p(admin, "students/002"), {
      ...student,
      year,
      group: "INVALID",
    }),
  );

  await assertSucceeds(updateDoc(p(admin, "students/001"), { year }));

  const batch = writeBatch(admin);

  batch.set(p(admin, "students/002"), {
    ...student,
    year,
  });

  batch.set(p(admin, "studentProfiles/002"), {
    nisn: "0123456789",
    gender: "P",
  });

  await assertSucceeds(batch.commit());

  await assertSucceeds(getDoc(p(officer, "students/002")));

  await assertFails(getDoc(p(officer, "studentProfiles/002")));

  await assertFails(getDoc(p(parent, "studentProfiles/002")));

  await assertFails(getDoc(p(other, "studentProfiles/002")));

  await assertFails(updateDoc(p(officer, "students/002"), { year }));

  await assertSucceeds(updateDoc(p(admin, classPath), { active: false }));

  await assertFails(
    setDoc(p(admin, "students/003"), {
      ...student,
      year,
    }),
  );

  await assertSucceeds(updateDoc(p(admin, "students/002"), { active: false }));

  assert.equal((await getDoc(p(admin, "students/001"))).data().year, year);

  console.log("Academic rules passed.");
} finally {
  await env.cleanup();
}
