import { randomBytes, createHash } from "node:crypto";
export const DAY = 86400000;
export const token = () => randomBytes(24).toString("hex");
export const digest = (s) => createHash("sha256").update(s).digest("hex");
export class Problem extends Error {
  constructor(message, status = 400) {
    super(message);
    this.status = status;
  }
}
export function check(value, msg = "Data tidak valid.", status) {
  if (!value) throw new Problem(msg, status);
  return value;
}
export const permit = (v) =>
  check(v, "Akses tidak diizinkan. Periksa akun dan sekolah.", 403);
export function text(s, max = 140) {
  check(
    typeof s === "string" &&
      s.trim() &&
      s.length <= max &&
      !/[\x00-\x1f]/.test(s),
    "Lengkapi isian dengan benar (maks. " + max + " karakter).",
  );
  return s.trim();
}
export function id(v) {
  check(
    typeof v === "string" && /^[\w-]{1,128}$/.test(v) && !/^__.*__$/.test(v),
    "ID tidak valid.",
  );
  return v;
}
export function email(v) {
  let s = text(v, 254).toLowerCase();
  check(/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(s), "Email tidak valid.");
  return s;
}
export function minute(v) {
  check(Number.isInteger(v) && v >= 0 && v < 1440, "Jam tidak valid.");
  return v;
}
export function local(ms, zone) {
  const dt = new Date(ms + zone * 3600000);
  return {
    day: dt.toISOString().slice(0, 10),
    minute: 60 * dt.getUTCHours() + dt.getUTCMinutes(),
    time: dt.toISOString().slice(11, 19),
  };
}
export function date(d) {
  check(
    typeof d === "string" &&
      /^20\d\d-\d\d-\d\d$/.test(d) &&
      Number.isFinite(Date.parse(d)) &&
      local(Date.parse(d), 0).day === d,
    "Tanggal tidak valid.",
  );
  return d;
}
export function initial(start = 420) {
  return {
    zone: 7,
    start,
    close: Math.max(720, start + 1),
    end: Math.max(870, start + 1),
    grace: 0,
    weekdays: [1, 2, 3, 4, 5],
    year: "",
  };
}
export function validateSchedule(c) {
  check(
    [7, 8, 9].includes(c.zone) &&
      Number.isInteger(c.grace) &&
      c.grace >= 0 &&
      c.grace <= 180,
    "Zona waktu atau toleransi tidak valid.",
  );
  check(
    minute(c.start) + c.grace < minute(c.close) &&
      minute(c.close) <= minute(c.end),
    "Penutupan harus setelah batas tepat waktu dan paling lambat saat pulang.",
  );
  check(
    Array.isArray(c.weekdays) &&
      c.weekdays.length &&
      c.weekdays.every((x) => Number.isInteger(x) && x >= 1 && x <= 7),
    "Pilih hari sekolah.",
  );
  return c;
}
export const version = (items, day) => items.findLast((i) => i.from <= day);
export function schedule(s, day) {
  return version(s.schedules, day);
}
export function session(s, day, now) {
  const c = schedule(s, day);
  if (!c) return { open: false, academic: false, closed: false };
  const { day: today, minute: m } = local(now, c.zone);
  const academic =
    !!c.year &&
    c.weekdays.includes(new Date(day).getUTCDay() || 7) &&
    !s.holidays.some((h) => h.day === day);
  const closed =
    day < today || (day === today && (m >= c.close || s.closed === day));
  return {
    academic,
    closed,
    open: academic && day === today && !closed,
    checkout: academic && day === today && m >= c.end,
  };
}
export function entitlement(s, now) {
  const remaining = Math.max(0, Math.ceil((s.until - now) / DAY));
  return {
    remaining,
    until: s.until,
    enabled: s.enabled,
    plan: !s.enabled
      ? "Ditangguhkan"
      : !remaining
        ? "Berakhir"
        : s.paid
          ? "Aktif"
          : "Uji coba",
  };
}
export function summary(p, day, s, now, entry) {
  const c = schedule(s, day),
    en = version(p.history, day);
  if (
    !entry &&
    (!en?.active || !c || en.year !== c.year || !session(s, day, now).academic)
  )
    return null;
  return {
    day,
    nis: p.nis,
    name: en?.name ?? p.name,
    group: en?.group ?? p.group,
    year: en?.year ?? p.year,
    zone: c?.zone ?? 7,
    status: session(s, day, now).closed ? "Alpa" : "Menunggu",
    arrival: "",
    departure: "",
    rev: 0,
    ...entry,
  };
}
export const resultStatus = (m, c) =>
  m <= c.start + c.grace ? "Tepat waktu" : "Terlambat";
export function correction(input, c, now, day) {
  const { status, arrival, departure } = input;
  check(["Hadir", "Izin", "Sakit", "Kosong", "Pulang saja"].includes(status));
  const time = (m) =>
    String(Math.floor(m / 60)).padStart(2, "0") +
    ":" +
    String(m % 60).padStart(2, "0") +
    ":00";
  const valid = (m) =>
    check(
      Date.parse(day) + (minute(m) - c.zone * 60) * 60000 <= now,
      "Waktu belum terjadi.",
    );
  if (status === "Hadir") valid(arrival);
  if (status === "Pulang saja" || (status === "Hadir" && departure != null)) {
    valid(departure);
    if (status === "Hadir")
      check(departure >= arrival, "Pulang mendahului masuk.");
  }
  return {
    arrival: status === "Hadir" ? time(arrival) : "",
    departure:
      status === "Pulang saja" || (status === "Hadir" && departure != null)
        ? time(departure)
        : "",
    status: status === "Hadir" ? resultStatus(arrival, c) : status,
  };
}
export function student(r) {
  check(
    typeof r.nis === "string" && /^\d{1,32}$/.test(r.nis),
    "NIS harus 1–32 digit.",
  );
  const nisn = r.nisn ?? "",
    gender = r.gender ?? "";
  check(
    typeof nisn === "string" &&
      /^(\d{10})?$/.test(nisn) &&
      ["", "L", "P"].includes(gender),
    "Periksa NISN dan jenis kelamin.",
  );
  return {
    nis: r.nis,
    nisn,
    name: text(r.name),
    group: id(r.group),
    gender,
    parent: r.parent ? email(r.parent) : "",
  };
}
export const safeStudent = ({ history, guardians, token, ...r }) => r;
export const hasClass = (m, r) =>
  m.role !== "teacher" || m.classes.includes(r.year + "/" + r.group);
export function audit(
  tx,
  root,
  actor,
  at,
  action,
  target,
  before = null,
  after = null,
  reason = "",
) {
  tx.create(root.collection("audit").doc(), {
    actor,
    at,
    action,
    target,
    before,
    after,
    reason,
    school: root.id,
  });
}
