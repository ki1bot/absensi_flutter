import assert from "node:assert/strict";
import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { getAuth } from "firebase-admin/auth";
import { digest } from "../domain.js";
assert.equal(process.env.GCLOUD_PROJECT, "demo-absensi");
assert.equal(process.env.FIRESTORE_EMULATOR_HOST, "127.0.0.1:8080");
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, "127.0.0.1:9099");
initializeApp();
const db = getFirestore();
const normalize = (v) =>
  Array.isArray(v)
    ? v.map(normalize)
    : v && typeof v === "object"
      ? Object.fromEntries(
          Object.keys(v)
            .sort()
            .map((k) => [k, normalize(v[k])]),
        )
      : v;
const users = (await getAuth().listUsers()).users.map((u) => u.uid).sort();
console.log("users", users.length, digest(JSON.stringify(users)));
for (const collection of [
  "schools",
  "members",
  "students",
  "cards",
  "entries",
  "audit",
  "events",
  "payments",
  "subscriptions",
  "outbox",
]) {
  const docs = (await db.collectionGroup(collection).get()).docs.map((d) => [
    d.ref.path,
    normalize(d.data()),
  ]);
  console.log(collection, docs.length, digest(JSON.stringify(docs)));
}
