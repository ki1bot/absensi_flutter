import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  initializeTestEnvironment,
  assertFails,
} from "@firebase/rules-unit-testing";
import {
  doc,
  collection,
  getDoc,
  getDocs,
  setDoc,
  deleteDoc,
  updateDoc,
  writeBatch,
  runTransaction,
  serverTimestamp,
  Timestamp,
} from "firebase/firestore";

const env = await initializeTestEnvironment({
  projectId: "demo-absensi",
  firestore: { rules: readFileSync("firestore.rules", "utf8") },
});

const db = (uid, verified = true) =>
  env.authenticatedContext(uid, { email_verified: verified }).firestore();

const owner = db("sekolahA");
const other = db("sekolahB");
const staff = db("guru");
const parent = db("wali");
const path = "schools/sekolahA";
const p = (client, suffix) => doc(client, `${path}/${suffix}`);

async function register(client, uid) {
  const ref = doc(client, `schools/${uid}`);
  const batch = writeBatch(client);

  batch.set(ref, {
    name: "Sekolah",
    operator: "Admin",
    owner: uid,
    zone: "Asia/Jakarta",
    minutes: 420,
  });
  batch.set(doc(ref, "members", uid), {
    name: "Admin",
    role: "admin",
    active: true,
  });

  await batch.commit();
}

try {
  await env.clearFirestore();
  await register(owner, "sekolahA");
  await register(other, "sekolahB");

  const pupils = Array.from({ length: 312 }, (_, i) =>
    String(i + 1).padStart(5, "0"),
  );

  async function importList(ids) {
    for (let i = 0; i < ids.length; i += 8) {
      await runTransaction(other, async (tx) => {
        const refs = ids
          .slice(i, i + 8)
          .map((n) => doc(other, `schools/sekolahB/students/${n}`));
        const snapshots = await Promise.all(refs.map((r) => tx.get(r)));

        for (const d of snapshots) {
          if (!d.exists()) {
            tx.set(d.ref, {
              name: `Siswa ${d.id}`,
              group: "7B",
              active: true,
              token: null,
            });
          }
        }
      });
    }
  }

  await importList(pupils.slice(0, 16));
  await importList(pupils);
  await importList(pupils);

  assert.equal(
    (await getDocs(collection(other, "schools/sekolahB/students"))).size,
    312,
  );

  await assertFails(register(db("belum", false), "belum"));
  await assertFails(getDoc(p(other, "students/001")));

  await setDoc(p(owner, "members/guru"), {
    name: "Guru",
    role: "gate",
    active: true,
  });
  await setDoc(p(owner, "members/wali"), {
    name: "Wali",
    role: "guardian",
    active: true,
  });

  await assertFails(updateDoc(p(staff, "members/guru"), { role: "admin" }));
  await assertFails(updateDoc(p(owner, "members/sekolahA"), { active: false }));

  const student = p(owner, "students/001");
  await setDoc(student, {
    name: "Ayu",
    group: "7A",
    active: true,
    token: null,
  });

  const t = "a".repeat(48);
  const next = "b".repeat(48);
  const batch = writeBatch(owner);

  batch.set(p(owner, `cards/${t}`), { nis: "001", active: true });
  batch.update(student, { token: t });
  await batch.commit();

  const link = p(owner, "members/wali/children/001");
  await setDoc(link, { name: "Ayu", group: "7A" });

  const clock = p(owner, "clocks/sekolahA");
  await setDoc(clock, { at: serverTimestamp() });

  const stamp = (await getDoc(clock)).data().at.toMillis();
  const shifted = new Date(stamp + 7 * 3600000).toISOString().slice(0, 10);
  const id = shifted.replaceAll("-", "");
  const start = Date.parse(`${shifted}T00:00:00+07:00`);
  const cut = Timestamp.fromMillis(start + 421 * 60000);

  const session = {
    start: Timestamp.fromMillis(start),
    end: Timestamp.fromMillis(start + 86400000),
    cut,
    open: true,
    by: "sekolahA",
  };

  await assertFails(setDoc(p(owner, "days/19990101"), session));
  await setDoc(p(owner, `days/${id}`), session);

  const entry = `days/${id}/entries/001`;
  const scan = (client) =>
    runTransaction(client, async (tx) => {
      const r = p(client, entry);
      if ((await tx.get(r)).exists()) return false;

      tx.set(p(client, "scanReceipts/guru"), {
        token: t,
        at: serverTimestamp(),
      });
      tx.set(r, {
        nis: "001",
        name: "Ayu",
        group: "7A",
        at: serverTimestamp(),
        cut,
        by: "guru",
      });
      return true;
    });

  const attempts = await Promise.all([scan(staff), scan(db("guru"))]);

  assert.equal(attempts.filter(Boolean).length, 1);
  assert.equal((await getDoc(p(parent, entry))).data().name, "Ayu");

  await assertFails(getDocs(collection(parent, `${path}/days/${id}/entries`)));
  await assertFails(getDoc(p(parent, `days/${id}/entries/002`)));
  await assertFails(updateDoc(p(owner, entry), { name: "Berubah" }));

  const swap = writeBatch(owner);
  swap.update(student, { token: next });
  swap.update(p(owner, `cards/${t}`), { active: false });
  swap.set(p(owner, `cards/${next}`), { nis: "001", active: true });
  await swap.commit();

  assert.equal((await getDoc(p(staff, `cards/${t}`))).data().active, false);

  await deleteDoc(link);
  await assertFails(getDoc(p(parent, entry)));

  await updateDoc(p(owner, "members/guru"), { active: false });
  await assertFails(getDoc(p(staff, entry)));

  console.log(
    "Lulus: impor, isolasi, peran, kartu, sesi WIB, transaksi ganda, dan pencabutan.",
  );
} finally {
  await env.cleanup();
}
