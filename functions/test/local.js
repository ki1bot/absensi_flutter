// Local-only HTTP adapter, synthetic mail, never deployed.
import assert from "node:assert/strict";
import { createServer } from "node:http";
import { initializeApp } from "firebase-admin/app";
import { getAuth } from "firebase-admin/auth";
import { getFirestore } from "firebase-admin/firestore";
import { execute } from "../service.js";
import { Problem, token } from "../domain.js";
assert.equal(process.env.GCLOUD_PROJECT, "demo-absensi");
assert.equal(process.env.FIRESTORE_EMULATOR_HOST, "127.0.0.1:8080");
assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST, "127.0.0.1:9099");
initializeApp();
const db = getFirestore(),
  auth = getAuth();
const mail = async (to, subject, text) =>
  console.log("SIMULASI EMAIL", to, subject, text);
const fixture = async () => {
  const password = token().slice(0, 12);
  const address = "admin" + password.slice(0, 4) + "@example.org";
  const u = await auth.createUser({
    email: address,
    password,
    emailVerified: true,
  });
  const run = (op, b) =>
    execute(
      {
        db,
        user: { uid: u.uid, email_verified: true, email: address },
        now: Date.now(),
      },
      op,
      { school: u.uid, ...b },
    );
  await run("found", {
    name: "SMP Uji Android",
    operator: "Admin Uji",
    start: 420,
    agreed: true,
  });
  await run("year", { start: 2026 });
  await run("room", {
    group: "7A",
    name: "Kelas 7A",
    year: "2026-2027",
    active: true,
  });
  await run("settings", {
    name: "SMP Uji Android",
    operator: "Admin Uji",
    zone: 7,
    start: 420,
    grace: 5,
    close: 1320,
    end: 1350,
    weekdays: [1, 2, 3, 4, 5, 6, 7],
  });
  await run("import", {
    year: "2026-2027",
    rows: Array.from({ length: 12 }, (_, i) => ({
      nis: "00" + i,
      group: "7A",
      name: "Siswa Uji " + i,
    })),
  });
  console.log("Admin sekolah", address, password);
  for (const role of ["principal", "gate", "guardian", "teacher", "super"]) {
    const email = role + password.slice(0, 4) + "@example.org";
    const account = await auth.createUser({
      email,
      password,
      emailVerified: true,
    });
    if (role === "super") {
      await auth.setCustomUserClaims(account.uid, { superAdmin: true });
    } else {
      let code;
      await execute(
        {
          db,
          user: { uid: u.uid, email_verified: true },
          now: Date.now(),
          mail: async (_, __, body) => {
            code = body.split("\n").at(-1);
          },
        },
        "invite",
        {
          school: u.uid,
          role,
          email,
          name: "Uji " + role,
          classes: ["2026-2027/7A"],
          scan: true,
          nis: "000",
        },
      );
      await execute(
        {
          db,
          user: { uid: account.uid, email_verified: true, email },
          now: Date.now(),
        },
        "accept",
        { code },
      );
    }
    console.log(role, email, password);
  }
};
if (process.argv.includes("--seed")) await fixture();
createServer(async (req, res) => {
  res.setHeader("content-type", "application/json");
  try {
    assert.equal(req.method, "POST");
    let raw = "";
    for await (const chunk of req) raw += chunk;
    const b = JSON.parse(raw);
    const user =
      req.headers.authorization && !["request", "activate"].includes(b.op)
        ? await auth.verifyIdToken(req.headers.authorization.substring(7), true)
        : undefined;
    const result = await execute(
      {
        db,
        auth,
        user,
        now: Date.now(),
        mail,
        ip: "local",
        activationHost: "demo-absensi.invalid",
      },
      b.op,
      b,
    );
    res.end(JSON.stringify(result));
  } catch (e) {
    const known = e instanceof Problem;
    res.statusCode = known ? e.status : 500;
    console.error(e.message);
    res.end(
      JSON.stringify({
        error: known ? e.message : "Hasil belum terkonfirmasi. Coba lagi.",
      }),
    );
  }
}).listen(5001, "127.0.0.1", () => console.log("Local API ready"));
