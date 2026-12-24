import { randomUUID } from "node:crypto";
import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { getMessaging } from "firebase-admin/messaging";
import { onRequest } from "firebase-functions/v2/https";
import { onDocumentCreated } from "firebase-functions/v2/firestore";
import { onSchedule } from "firebase-functions/v2/scheduler";
import { setGlobalOptions } from "firebase-functions/v2";
import { info, error } from "firebase-functions/logger";
import { sendMail } from "./mail.js";
import { Problem, check, id } from "./domain.js";
import { execute } from "./service.js";
import { deliver, retryQueue } from "./notifications.js";
initializeApp();
setGlobalOptions({ region: "asia-southeast2" });
const db = getFirestore(),
  auth = getAuth();
export async function handler(req, res) {
  const request = randomUUID(),
    start = Date.now();
  let op;
  res.set("Cache-Control", "no-store");
  try {
    check(
      req.method === "POST" &&
        req.is("application/json") &&
        req.body &&
        typeof req.body === "object" &&
        !Array.isArray(req.body) &&
        req.rawBody?.length <= 512000,
      "Permintaan tidak didukung.",
    );
    op = id(req.body.op);
    let user;
    if (!["request", "activate"].includes(op)) {
      try {
        user = await auth.verifyIdToken(
          req.get("Authorization")?.replace(/^Bearer /, ""),
          true,
        );
      } catch {
        throw new Problem("Sesi berakhir. Silakan masuk kembali.", 401);
      }
    }
    const data = await execute(
      {
        db,
        user,
        auth,
        mail: sendMail,
        now: Date.now(),
        ip: req.ip,
        activationHost: process.env.GCLOUD_PROJECT + ".web.app",
      },
      op,
      req.body,
    );
    res.json(data);
  } catch (e) {
    const known = e instanceof Problem;
    if (!known) error("backend_error", { request, code: e.code ?? "unknown" });
    res.status(known ? e.status : 500).json({
      error: known ? e.message : "Hasil belum terkonfirmasi. Coba lagi.",
      request,
    });
  } finally {
    info("request", {
      request,
      operation: op,
      ms: Date.now() - start,
      status: res.statusCode,
    });
  }
}
export const api = onRequest(
  { secrets: ["SMTP_PASSWORD"], memory: "512MiB", timeoutSeconds: 120 },
  handler,
);
export const health = onRequest(async (_, res) => {
  await db.doc("health/probe").get();
  res.json({ ok: true });
});
const send = async (body, uid) => {
  const target = await auth.getUser(uid);
  if (target.disabled || !target.emailVerified) return "skipped";
  return getMessaging().send(body);
};
export const dispatch = onDocumentCreated(
  "schools/{school}/outbox/{event}",
  (event) => deliver(db, event.data.ref, Date.now(), send),
);
export const retry = onSchedule("every 1 minutes", async () => {
  info("queue", { size: await retryQueue(db, Date.now(), send) });
});
