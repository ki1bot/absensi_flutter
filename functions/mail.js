import nodemailer from "nodemailer";
import { check } from "./domain.js";

export function smtpTransport(env, ca) {
  const port = Number(env.SMTP_PORT || 465);
  check(
    env.SMTP_HOST &&
      env.SMTP_USER &&
      env.SMTP_PASSWORD &&
      env.MAIL_FROM &&
      Number.isInteger(port) &&
      port > 0 &&
      port <= 65535,
    "Layanan email belum dikonfigurasi.",
    503,
  );
  return nodemailer.createTransport({
    host: env.SMTP_HOST,
    port,
    secure: port === 465 || port === 2465,
    requireTLS: true,
    tls: { minVersion: "TLSv1.2", ...(ca ? { ca } : {}) },
    auth: { user: env.SMTP_USER, pass: env.SMTP_PASSWORD },
    connectionTimeout: 10000,
    greetingTimeout: 10000,
    socketTimeout: 20000,
  });
}

export function sendMail(to, subject, text, env = process.env, ca) {
  return smtpTransport(env, ca).sendMail({
    from: env.MAIL_FROM,
    to,
    subject,
    text,
  });
}
