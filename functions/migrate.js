import { initializeApp } from "firebase-admin/app";
import { FieldValue, getFirestore } from "firebase-admin/firestore";
import { isDeepStrictEqual } from "node:util";
import { pathToFileURL } from "node:url";
import {
  audit,
  check,
  DAY,
  date,
  id,
  initial,
  local,
  token,
  validateSchedule,
} from "./domain.js";

// Run during a write freeze. The root schema marker is published last.
// Do not infer past absences from the current roster.
export async function migrate(db, school, year, now, apply = false) {
  const root = db.collection("schools").doc(id(school));
  const source = await root.get();
  const s = source.data();
  check(
    s?.owner && /^20\d\d-20\d\d$/.test(year),
    "Periksa sekolah dan tahun ajaran.",
  );
  if (s.schedules) return { alreadyMigrated: true };
  const [settings, classes, holidays, students, members, days, archive] =
    await Promise.all([
      db.doc(root.path + "/academic/settings").get(),
      root.collection("academicYears/" + year + "/classes").get(),
      root.collection("holidays").get(),
      root.collection("students").get(),
      root.collection("members").get(),
      root.collection("days").listDocuments(),
      root.collection("pilotEntries").get(),
    ]);
  check(
    !settings.data()?.year || settings.data().year === year,
    "Tahun aktif berbeda.",
  );
  const previous = s.pilotMigration;
  const enrollmentDates = new Set(
    students.docs
      .filter((d) => d.data().studentId)
      .map((d) => d.data().history?.[0]?.from),
  );
  const from = date(
    previous?.from ??
      enrollmentDates.values().next().value ??
      local(now, 7).day,
  );
  check(
    (!previous || previous.year === year) &&
      (enrollmentDates.size === 0 ||
        (enrollmentDates.size === 1 && enrollmentDates.has(from))),
    "Tanggal efektif atau tahun migrasi sebelumnya tidak cocok. Periksa checkpoint.",
  );
  const config = validateSchedule({
    ...initial(s.minutes),
    year,
    from,
    weekdays: settings.data()?.weekdays ?? [1, 2, 3, 4, 5],
  });
  const rooms = new Map(
    classes.docs.map((d) => [d.id, { group: d.id, year, ...d.data() }]),
  );
  const guardians = new Map(),
    writes = [];
  const studentIds = new Set(students.docs.map((d) => d.id));
  for (const d of members.docs) {
    const children = (await d.ref.collection("children").get()).docs.map(
      (x) => x.id,
    );
    for (const n of children) {
      check(
        studentIds.has(n),
        "Relasi wali merujuk ke siswa yang tidak ditemukan. Periksa data pilot.",
      );
      guardians.set(n, [...(guardians.get(n) ?? []), d.id]);
    }
    writes.push(
      [d.ref, { children }],
      [db.doc("users/" + d.id + "/schools/" + school), { name: s.name }],
    );
  }
  for (const d of students.docs) {
    const p = d.data();
    const profile = (
      await root.collection("studentProfiles").doc(d.id).get()
    ).data();
    if (!rooms.has(p.group))
      rooms.set(p.group, { group: p.group, year, name: p.group, active: true });
    if (p.token) {
      const card = (await root.collection("cards").doc(p.token).get()).data();
      check(
        card?.nis === d.id && card.active,
        "Pemetaan kartu tidak cocok. Periksa data pilot.",
      );
    }
    if (!p.studentId)
      writes.push([
        d.ref,
        {
          studentId: token(),
          nis: d.id,
          year: p.year ?? year,
          gender: profile?.gender ?? "",
          nisn: profile?.nisn ?? "",
          parent: "",
          rev: 1,
          guardians: guardians.get(d.id) ?? [],
          history: [
            {
              name: p.name,
              group: p.group,
              year: p.year ?? year,
              active: p.active,
              from,
            },
          ],
        },
      ]);
  }
  const archived = new Map(archive.docs.map((d) => [d.id, d]));
  let entries = 0;
  for (const day of days) {
    const docs = await day.collection("entries").get();
    for (const d of docs.docs) {
      const e = d.data();
      const archiveId = day.id + "_" + d.id;
      const copy = archived.get(archiveId);
      const original = e.rev ? copy?.data() : e;
      check(
        original?.at?.toMillis && original?.cut?.toMillis,
        "Timestamp atau arsip absensi pilot tidak tersedia. Periksa checkpoint.",
      );
      const at = original.at.toMillis(),
        when = local(at, 7);
      const projected = {
        name: original.name,
        group: original.group,
        nis: d.id,
        year: when.day < from ? "Pilot" : year,
        day: when.day,
        zone: 7,
        arrival: when.time,
        departure: "",
        actor: original.by,
        at,
        status: at < original.cut.toMillis() ? "Tepat waktu" : "Terlambat",
        rev: 1,
      };
      entries++;
      if (copy) archived.delete(archiveId);
      if (e.rev) {
        check(
          isDeepStrictEqual(e, projected),
          "Entri hasil migrasi berbeda dari arsip asli. Periksa checkpoint.",
        );
        continue;
      }
      check(
        !copy || isDeepStrictEqual(copy.data(), original),
        "Arsip absensi berbeda dari entri pilot. Periksa checkpoint.",
      );
      // Preserve the original Timestamp and cutoff on a separate, immutable document.
      if (!copy)
        writes.push([root.collection("pilotEntries").doc(archiveId), original]);
      writes.push([d.ref, projected, false]);
    }
  }
  check(
    archived.size === 0,
    "Arsip absensi tidak memiliki entri pilot. Periksa checkpoint.",
  );
  if (apply) {
    let updatedAt = source.updateTime;
    let batches = previous?.batches ?? 0;
    for (let i = 0; i < writes.length; i += 300) {
      const batch = db.batch();
      for (const [ref, data, merge = true] of writes.slice(i, i + 300))
        batch.set(ref, data, { merge });
      batch.update(
        root,
        { pilotMigration: { year, from, batches: ++batches } },
        { lastUpdateTime: updatedAt },
      );
      updatedAt = (await batch.commit()).at(-1).writeTime;
    }
    await db.runTransaction(async (tx) => {
      const current = await tx.get(root);
      check(
        current.updateTime?.isEqual(updatedAt),
        "Tenant berubah selama migrasi. Periksa checkpoint lalu ulangi.",
      );
      tx.update(root, {
        pilotMigration: FieldValue.delete(),
        schedules: [config],
        years: [year],
        rooms: [...rooms.values()],
        holidays: holidays.docs.map((d) => ({
          day: d.id.replace(/(\d{4})(\d\d)(\d\d)/, "$1-$2-$3"),
          name: d.data().name,
        })),
        enabled: true,
        paid: false,
        activated: now,
        until: now + 7 * DAY,
      });
      audit(tx, root, "migration", now, "Migrasi pilot", school, null, {
        entries,
        students: students.size,
      });
    });
  }
  return {
    applied: apply,
    entries,
    students: students.size,
    members: members.size,
  };
}
if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [projectId, school, year, flag] = process.argv.slice(2);
  check(projectId && school && year, "Argumen: PROJECT TENANT TAHUN [--apply]");
  initializeApp({ projectId });
  console.log(
    await migrate(getFirestore(), school, year, Date.now(), flag === "--apply"),
  );
}
