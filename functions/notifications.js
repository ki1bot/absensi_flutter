import { randomUUID } from "node:crypto";
// A lease prevents the creation trigger and the scheduled retry from sending together.
export async function deliver(db, ref, now, send) {
  const lease = randomUUID();
  const job = await db.runTransaction(async (tx) => {
    const j = (await tx.get(ref)).data();
    if (!j || j.due == null || j.due > now) return;
    if (j.attempts >= 5) {
      tx.update(ref, { state: "failed", due: null });
      return;
    }
    tx.update(ref, { lease, due: now + 120000, attempts: j.attempts + 1 });
    return j;
  });
  if (!job) return;
  const root = ref.parent.parent;
  let retry = false,
    any = false,
    failed = false;
  for (const uid of job.recipients) {
    const devices = await db
      .collection("devices")
      .where("uid", "==", uid)
      .get();
    for (const d of devices.docs) {
      const receipt = ref.collection("deliveries").doc(d.id);
      const [tenant, member, device, last, student] = (
        await db.getAll(
          root,
          root.collection("members").doc(uid),
          d.ref,
          receipt,
          root.collection("students").doc(job.nis),
        )
      ).map((x) => x.data());
      if (
        !tenant?.enabled ||
        !member?.active ||
        member.role !== "guardian" ||
        !member.children.includes(job.nis) ||
        !student?.guardians.includes(uid) ||
        device?.uid !== uid
      )
        continue;
      if (last?.state === "sent") {
        any = true;
        continue;
      }
      if (last?.state === "invalid") {
        failed = true;
        continue;
      }
      const attempt = receipt.collection("attempts").doc(lease);
      let outcome;
      try {
        const provider = await send(
          {
            token: device.token,
            notification: {
              title: "Absensi Siswa",
              body: "Ada pembaruan kehadiran. Buka aplikasi untuk melihat detail.",
            },
            android: { notification: { tag: ref.id, visibility: "private" } },
            data: { school: root.id, event: ref.id },
          },
          uid,
        );
        outcome = {
          state: provider === "skipped" ? "skipped" : "sent",
          provider,
          at: now,
        };
        any ||= provider !== "skipped";
      } catch (e) {
        const invalid = [
          "messaging/registration-token-not-registered",
          "messaging/invalid-registration-token",
        ].includes(e.code);
        outcome = {
          state: invalid ? "invalid" : "retry",
          code: e.code ?? "unavailable",
          at: now,
        };
        retry ||= !invalid;
        failed = true;
      }
      const batch = db.batch();
      batch.set(receipt, outcome);
      batch.create(attempt, outcome);
      await batch.commit();
    }
  }
  const again = retry && job.attempts + 1 < 5;
  await db.runTransaction(async (tx) => {
    if ((await tx.get(ref)).data()?.lease !== lease) return;
    tx.update(ref, {
      state: again ? "retry" : failed ? "failed" : any ? "sent" : "no-device",
      due: again ? now + 60000 * 2 ** job.attempts : null,
    });
  });
}
export async function retryQueue(db, now, send) {
  const pending = await db
    .collectionGroup("outbox")
    .where("due", ">", 0)
    .where("due", "<=", now)
    .limit(200)
    .get();
  for (let i = 0; i < pending.size; i += 10)
    await Promise.all(
      pending.docs.slice(i, i + 10).map((d) => deliver(db, d.ref, now, send)),
    );
  return pending.size;
}
