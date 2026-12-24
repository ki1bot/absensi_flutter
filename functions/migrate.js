import { initializeApp } from "firebase-admin/app";
import { getFirestore } from "firebase-admin/firestore";
import { pathToFileURL } from "node:url";
import {
  audit,
  check,
  DAY,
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
  const s = (await root.get()).data();
  check(
    s?.owner && /^20\d\d-20\d\d$/.test(year),
    "Periksa sekolah dan tahun ajaran.",
  );
  if (s.schedules) return { alreadyMigrated: true };
  const [settings, classes, holidays, students, members, days] =
    await Promise.all([
      db.doc(root.path + "/academic/settings").get(),
      root.collection("academicYears/" + year + "/classes").get(),
      root.collection("holidays").get(),
      root.collection("students").get(),
      root.collection("members").get(),
      root.collection("days").listDocuments(),
    ]);
  check(
    !settings.data()?.year || settings.data().year === year,
    "Tahun aktif berbeda.",
  );
  const from = local(now, 7).day;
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
  for (const d of members.docs) {
    const children = (await d.ref.collection("children").get()).docs.map(
      (x) => x.id,
    );
    for (const n of children)
      guardians.set(n, [...(guardians.get(n) ?? []), d.id]);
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
  let entries = 0;
  for (const day of days) {
    const docs = await day.collection("entries").get();
    for (const d of docs.docs) {
      const e = d.data();
      if (e.rev) continue;
      const at = e.at.toMillis(),
        when = local(at, 7);
      // Preserve the original Timestamp and cutoff on a separate, immutable document.
      writes.push([
        root.collection("pilotEntries").doc(day.id + "_" + d.id),
        e,
      ]);
      writes.push([
        d.ref,
        {
          name: e.name,
          group: e.group,
          nis: d.id,
          year: when.day < from ? "Pilot" : year,
          day: when.day,
          zone: 7,
          arrival: when.time,
          departure: "",
          actor: e.by,
          at,
          status: at < e.cut.toMillis() ? "Tepat waktu" : "Terlambat",
          rev: 1,
        },
        false,
      ]);
      entries++;
    }
  }
  if (apply) {
    for (let i = 0; i < writes.length; i += 300) {
      const batch = db.batch();
      for (const [ref, data, merge = true] of writes.slice(i, i + 300))
        batch.set(ref, data, { merge });
      await batch.commit();
    }
    await db.runTransaction(async (tx) => {
      check(!(await tx.get(root)).data().schedules, "Sudah dimigrasi.");
      tx.update(root, {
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
