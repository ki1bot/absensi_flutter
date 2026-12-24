import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import { SMTPServer } from "smtp-server";
import { sendMail } from "../mail.js";

test("SMTP uses authenticated STARTTLS and delivers the activation URL", async () => {
  const folder = mkdtempSync(join(tmpdir(), "absensi-smtp-"));
  const keyName = join(folder, "key.pem"),
    certificateName = join(folder, "cert.pem");
  let server;
  try {
    execFileSync(
      "openssl",
      [
        "req",
        "-x509",
        "-newkey",
        "rsa:2048",
        "-noenc",
        "-days",
        "1",
        "-subj",
        "/CN=localhost",
        "-addext",
        "subjectAltName=DNS:localhost",
        "-keyout",
        keyName,
        "-out",
        certificateName,
      ],
      { stdio: "ignore" },
    );
    const cert = readFileSync(certificateName);
    let received,
      authenticatedWithTLS = false;
    server = new SMTPServer({
      key: readFileSync(keyName),
      cert,
      onAuth(auth, session, callback) {
        authenticatedWithTLS = session.secure;
        if (auth.username === "fixture" && auth.password === "smtp-fixture")
          callback(null, { user: auth.username });
        else callback(new Error("Invalid fixture credentials"));
      },
      onData(stream, session, callback) {
        stream.setEncoding("utf8");
        let body = "";
        stream.on("data", (part) => {
          body += part;
        });
        stream.on("end", () => {
          received = {
            recipients: session.envelope.rcptTo.map(
              (recipient) => recipient.address,
            ),
            body: body.replace(/=\r?\n/g, ""),
          };
          callback();
        });
      },
    });
    await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
    const url =
      "https://demo-absensi.invalid/account/complete#" + "a".repeat(48);
    const SMTP_PORT = server.server.address().port;
    const env = {
      SMTP_HOST: "localhost",
      SMTP_PORT,
      SMTP_USER: "fixture",
      SMTP_PASSWORD: "smtp-fixture",
      MAIL_FROM: "absensi@example.test",
    };
    await sendMail("uji@example.test", "Aktifkan akun", url, env, cert);
    assert.equal(authenticatedWithTLS, true);
    assert.deepEqual(received.recipients, ["uji@example.test"]);
    assert.ok(received.body.includes(url));
  } finally {
    if (server) await new Promise((resolve) => server.close(resolve));
    rmSync(folder, { recursive: true, force: true });
  }
});
