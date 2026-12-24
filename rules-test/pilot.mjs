import { readFileSync } from "node:fs";
import {
  initializeTestEnvironment,
  assertFails,
} from "@firebase/rules-unit-testing";
import {
  getDoc,
  getDocs,
  setDoc,
  updateDoc,
  deleteDoc,
  doc,
  collection,
} from "firebase/firestore";
import { academicPaths } from "./academic.mjs";
import assert from "node:assert/strict";

assert.equal(process.env.FIRESTORE_EMULATOR_HOST, "127.0.0.1:8080");
const env = await initializeTestEnvironment({
  projectId: "demo-absensi",
  firestore: { rules: readFileSync("firestore.rules", "utf8") },
});
try {
  const targets = [
    "schools/A",
    "schools/B/students/001",
    "schools/A/students/001",
    "schools/A/cards/test",
    "schools/A/days/20261221/entries/001",
    "schools/A/audit/one",
    "schools/A/members/admin",
    "schools/A/outbox/job",
    "schools/A/events/in",
    "payments/ref",
    "invitations/code",
    "challenges/test",
    "activationLinks/test",
    "activationRequests/test",
    "devices/device",
    "platformAudit/event",
    ...academicPaths,
  ];
  const clients = [
    env.unauthenticatedContext(),
    env.authenticatedContext("admin", { email_verified: true }),
    env.authenticatedContext("platform", {
      email_verified: true,
      superAdmin: true,
    }),
  ];
  for (const client of clients) {
    const db = client.firestore();
    await assertFails(getDocs(collection(db, "schools")));
    for (const path of targets) {
      const ref = doc(db, path);
      await assertFails(getDoc(ref));
      await assertFails(setDoc(ref, { active: true }));
      await assertFails(updateDoc(ref, { active: false }));
      await assertFails(deleteDoc(ref));
    }
  }
  console.log(
    "PASS: " +
      clients.length * (1 + 4 * targets.length) +
      " direct SDK requests denied",
  );
} finally {
  await env.cleanup();
}
