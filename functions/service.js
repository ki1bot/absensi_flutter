import {
  accept,
  account,
  createSchool,
  memberships,
  throttle,
} from "./accounts.js";
import { record, report } from "./attendance.js";
import { administer } from "./school.js";
import {
  audit,
  check,
  DAY,
  digest,
  entitlement,
  hasClass,
  id,
  local,
  permit,
  safeStudent,
  schedule,
  session,
  text,
} from "./domain.js";

async function platform(ctx, op, b) {
  const { db, user, now } = ctx;
  permit(user.superAdmin === true);
  const logs = db.collection("platformAudit");
  return db.runTransaction(async (tx) => {
    if (op === "platform")
      return {
        items: (await tx.get(db.collection("schools"))).docs
          .filter((d) => d.data().schedules)
          .map((d) => ({
            id: d.id,
            name: d.data().name,
            ...entitlement(d.data(), now),
          })),
      };
    if (op === "pending")
      return {
        items: (
          await tx.get(
            db.collection("payments").where("status", "==", "Menunggu"),
          )
        ).docs.map((d) => ({ id: d.id, ...d.data() })),
      };
    if (op === "platformAudit")
      return {
        items: (await tx.get(logs.orderBy("at", "desc").limit(200))).docs.map(
          (d) => d.data(),
        ),
      };
    const root = db.collection("schools").doc(id(b.school));
    const s = (await tx.get(root)).data();
    check(s?.schedules, "Sekolah tidak ditemukan.");
    const reason = text(b.reason, 400);
    let action, patch;
    if (op === "toggle") {
      check(typeof b.enabled === "boolean");
      action = b.enabled ? "Aktifkan sekolah" : "Tangguhkan sekolah";
      patch = { enabled: b.enabled };
    } else {
      const ref = db.collection("payments").doc(id(b.payment)),
        payment = (await tx.get(ref)).data();
      check(
        op === "decide" &&
          s.pending === ref.id &&
          payment?.school === root.id &&
          payment.status === "Menunggu" &&
          typeof b.approve === "boolean",
        "Pengajuan sudah diproses atau tidak sah.",
      );
      action = b.approve ? "Verifikasi pembayaran" : "Tolak pembayaran";
      patch = { pending: null };
      if (b.approve) {
        const from = Math.max(s.until, now);
        patch.until = from + 30 * DAY;
        patch.paid = true;
        tx.create(root.collection("subscriptions").doc(ref.id), {
          from,
          until: patch.until,
          amount: payment.amount,
        });
      }
      tx.update(ref, {
        status: b.approve ? "Disetujui" : "Ditolak",
        reason,
        reviewedAt: now,
        reviewer: user.uid,
      });
    }
    tx.update(root, patch);
    const before = entitlement(s, now),
      after = entitlement({ ...s, ...patch }, now);
    audit(
      tx,
      root,
      user.uid,
      now,
      action,
      b.payment ?? root.id,
      before,
      after,
      reason,
    );
    tx.create(logs.doc(), {
      action,
      actor: user.uid,
      at: now,
      target: root.id,
      payment: b.payment ?? null,
      before,
      after,
      reason,
    });
    return {};
  });
}

export async function execute(ctx, op, b) {
  const { db, now, user } = ctx;
  if (["request", "activate"].includes(op)) return account(ctx, op, b);
  permit(user?.uid && user.email_verified === true);
  id(user.uid);
  if (op === "schools") return memberships(db, user, now);
  if (["platform", "pending", "platformAudit", "toggle", "decide"].includes(op))
    return platform(ctx, op, b);
  permit(!user.superAdmin);
  if (op === "accept") return accept(ctx, b);
  if (op === "found") {
    check(b.agreed === true);
    await createSchool(db, user.uid, b, now);
    return {};
  }
  if (op === "device") {
    const token = text(b.token, 4096),
      ref = db.collection("devices").doc(digest(token));
    await db.runTransaction(async (tx) => {
      if (b.remove) {
        if ((await tx.get(ref)).data()?.uid === user.uid) tx.delete(ref);
      } else tx.set(ref, { token, uid: user.uid, at: now });
    });
    return {};
  }
  const root = db.collection("schools").doc(id(b.school));
  if (op === "invite")
    await throttle(db, "invite:" + root.id + ":" + user.uid, 100, 3600000, now);
  const result = await db.runTransaction(async (tx) => {
    const [s, m] = (
      await tx.getAll(root, root.collection("members").doc(user.uid))
    ).map((d) => d.data());
    permit(
      s?.enabled &&
        m?.active &&
        ["guardian", "gate", "teacher", "principal", "admin"].includes(m.role),
    );
    const today = local(now, s.schedules.at(-1).zone).day;
    const current = schedule(s, today);
    const admin = m.role === "admin";
    const scoped = { ...ctx, root, s, m, today, tx };
    if (op === "home") {
      const rooms = s.rooms.filter((r) => hasClass(m, r));
      return {
        today,
        name: s.name,
        role: m.role,
        member: m.name,
        classes: m.classes ?? [],
        scan: admin || m.role === "gate" || m.scan === true,
        correct: admin || m.correct === true,
        current,
        session: session(s, today, now),
        ...entitlement(s, now),
        ...(["teacher", "principal", "admin"].includes(m.role)
          ? { rooms }
          : {}),
        ...(admin
          ? {
              years: s.years,
              operator: s.operator,
              holidays: s.holidays,
              latest: s.schedules.at(-1),
            }
          : {}),
      };
    }
    if (op === "scan" || op === "correct")
      return record(scoped, b, op === "correct");
    if (op === "report") return report(scoped, b);
    if (op === "students") {
      permit(["teacher", "principal", "admin"].includes(m.role));
      let query = root.collection("students").orderBy("__name__");
      if (b.cursor) query = query.startAfter(id(b.cursor));
      const docs = (await tx.get(query.limit(500))).docs;
      return {
        cursor: docs.length === 500 ? docs.at(-1).id : null,
        items: docs
          .map((d) => d.data())
          .filter((p) => hasClass(m, p))
          .map((p) =>
            admin
              ? { ...safeStudent(p), token: p.token }
              : {
                  nis: p.nis,
                  name: p.name,
                  year: p.year,
                  group: p.group,
                  active: p.active,
                },
          ),
      };
    }
    if (op === "notifications" || op === "open") {
      permit(m.role === "guardian");
      const jobs = root.collection("outbox");
      if (op === "open") {
        const ref = jobs.doc(id(b.event));
        const job = (await tx.get(ref)).data();
        permit(
          job?.recipients.includes(user.uid) && m.children.includes(job.nis),
        );
        tx.set(ref.collection("reads").doc(user.uid), { at: now });
        return { day: job.day, nis: job.nis };
      }
      const docs = (
        await tx.get(jobs.where("recipients", "array-contains", user.uid))
      ).docs
        .filter((d) => m.children.includes(d.data().nis))
        .sort((a, b) => b.data().at - a.data().at)
        .slice(0, 100);
      const reads = docs.length
        ? await tx.getAll(
            ...docs.map((d) => d.ref.collection("reads").doc(user.uid)),
          )
        : [];
      return {
        items: docs.map((d, i) => {
          const { day, mode, late, nis, at } = d.data();
          return { day, mode, late, nis, at, id: d.id, read: reads[i].exists };
        }),
      };
    }
    permit(admin);
    return administer(scoped, op, b);
  });
  if (result.send) {
    const { address, code } = result.send;
    try {
      await ctx.mail(
        address,
        "Undangan Absensi Siswa",
        "Masuk atau daftar dengan email ini di Absensi Siswa. Pilih Terima undangan dan masukkan kode berikut dalam 48 jam.\n" +
          code,
      );
      return { sent: true };
    } catch {
      return { sent: false, code };
    }
  }
  return result;
}
