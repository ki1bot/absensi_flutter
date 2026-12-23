import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';

import 'store.dart';
import 'documents.dart';
import 'ui.dart';

class Academic {
  Academic(this.s);

  final School s;

  Ref get settings => s.root.collection('academic').doc('settings');

  Col get years => s.root.collection('academicYears');

  Col get profiles => s.root.collection('studentProfiles');

  Col get holidays => s.root.collection('holidays');

  Col classes(String year) => years.doc(docId(year)).collection('classes');

  Future<String?> activeYear() async {
    final data = (await settings.get(server)).data();

    return data?['year'] as String?;
  }

  Future<void> createYear(String input) async {
    final year = int.tryParse(input);

    if (year == null || year < 2000 || year > 2098) {
      throw const FormatException('Gunakan empat digit tahun awal.');
    }

    final id = '$year-${year + 1}';
    final ref = years.doc(id);

    await s.db.runTransaction((tx) async {
      if ((await tx.get(ref)).exists) {
        throw StateError('Tahun ajaran sudah terdaftar.');
      }

      tx.set(ref, {'start': year, 'end': year + 1});
    });
  }

  Future<void> activate(String year) async {
    await s.db.runTransaction((tx) async {
      final ref = years.doc(year);

      if (!(await tx.get(ref)).exists) {
        throw StateError('Tahun ajaran tidak ditemukan.');
      }

      final old = (await tx.get(settings)).data();

      tx.set(settings, {
        'year': year,
        'weekdays': old?['weekdays'] ?? [1, 2, 3, 4, 5],
      });
    });
  }

  Future<void> createClass(String year, String code, String name) async {
    code = code.toUpperCase().trim();

    if (!RegExp(r'^[A-Z0-9_-]{1,32}$').hasMatch(code)) {
      throw const FormatException('Kode kelas: 1–32 huruf, angka, - atau _.');
    }

    final ref = classes(year).doc(code);

    await s.db.runTransaction((tx) async {
      if ((await tx.get(ref)).exists) {
        throw StateError('Kode kelas sudah digunakan.');
      }

      tx.set(ref, {'name': label(name), 'active': true});
    });
  }

  Future<Map<String, RowData>> available(String year) async {
    final docs = await s.pages(classes(year).where('active', isEqualTo: true));

    return {for (final d in docs) d.id: d.data()};
  }

  Future<void> saveStudent({
    required String nis,
    required String name,
    required String year,
    required String group,
    required String nisn,
    required String gender,
    required bool create,
  }) async {
    if (!RegExp(r'^[0-9]{1,32}$').hasMatch(nis)) {
      throw const FormatException('NIS harus 1–32 digit.');
    }

    if (nisn.isNotEmpty && !RegExp(r'^[0-9]{10}$').hasMatch(nisn)) {
      throw const FormatException('NISN harus kosong atau 10 digit.');
    }

    if (!['', 'L', 'P'].contains(gender)) {
      throw const FormatException('Jenis kelamin: L, P, atau kosong.');
    }

    final ref = s.students.doc(nis);

    await s.db.runTransaction((tx) async {
      final config = (await tx.get(settings)).data();

      final room = (await tx.get(classes(year).doc(group))).data();

      final old = (await tx.get(ref)).data();

      if (config?['year'] != year || room?['active'] != true) {
        throw StateError('Tahun atau kelas tidak aktif.');
      }

      if (create && old != null) {
        throw StateError('NIS sudah terdaftar.');
      }

      if (!create && old == null) {
        throw StateError('Siswa tidak ditemukan.');
      }

      tx.set(ref, {
        'name': label(name),
        'group': group,
        'year': year,
        'active': old?['active'] ?? true,
        'token': old?['token'],
      });

      tx.set(profiles.doc(nis), {'nisn': nisn, 'gender': gender});
    });
  }

  Future<void> importStudents(
    String year,
    List<ImportRow> rows,
    void Function(int) progress,
  ) async {
    if (rows.any((r) => !['Baru', 'Identik'].contains(r.kind))) {
      throw StateError('Selesaikan kesalahan impor.');
    }

    var done = 0;

    for (final r in rows) {
      await s.db.runTransaction((tx) async {
        final config = (await tx.get(settings)).data();

        final room = (await tx.get(classes(year).doc(r.group))).data();

        final ref = s.students.doc(r.nis);
        final old = (await tx.get(ref)).data();

        if (config?['year'] != year || room?['active'] != true) {
          throw StateError('Kelas tidak tersedia pada baris ${r.line}.');
        }

        if (old != null &&
            (old['name'] != r.name ||
                old['group'] != r.group ||
                (old['year'] != null && old['year'] != year))) {
          throw StateError('Konflik pada baris ${r.line}.');
        }

        if (old == null || old['year'] == null) {
          tx.set(ref, {
            'name': r.name,
            'group': r.group,
            'year': year,
            'active': old?['active'] ?? true,
            'token': old?['token'],
          });
        }
      });

      progress(++done);
    }
  }
}

class AcademicPage extends StatefulWidget {
  const AcademicPage(this.school, {super.key});

  final School school;

  @override
  State<AcademicPage> createState() => _AcademicPage();
}

class _AcademicPage extends State<AcademicPage> with Task<AcademicPage> {
  late final a = Academic(widget.school);

  String? year;

  List<QueryDocumentSnapshot<RowData>> years = [];
  List<QueryDocumentSnapshot<RowData>> rooms = [];
  List<QueryDocumentSnapshot<RowData>> holidays = [];

  List<int> weekdays = [];

  @override
  void initState() {
    super.initState();
    run(load);
  }

  Future<void> load() async {
    final config = (await a.settings.get(server)).data();

    year = config?['year'] as String?;

    weekdays = List<int>.from(config?['weekdays'] ?? []);

    years = await a.s.pages(a.years);

    rooms = year == null ? [] : await a.s.pages(a.classes(year!));

    holidays = await a.s.pages(a.holidays);
  }

  Future<void> addYear() async {
    final v = await ask(context, 'Tahun ajaran baru', ['Tahun awal']);

    if (v == null) return;

    await a.createYear(v.first);
    await load();
  }

  Future<void> addRoom() async {
    final selected = year!;

    final v = await ask(context, 'Tambah kelas', ['Kode kelas', 'Nama kelas']);

    if (v == null) return;

    await a.createClass(selected, v[0], v[1]);

    await load();
  }

  Future<void> editRoom(QueryDocumentSnapshot<RowData> room) async {
    final v = await ask(
      context,
      'Ubah nama kelas',
      ['Nama kelas'],
      initial: [room.data()['name'] as String],
    );

    if (v == null) return;

    await room.reference.update({'name': label(v.first)});

    await load();
  }

  Future<void> addHoliday() async {
    final now = await a.s.today();

    if (!mounted) return;

    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(now.year, now.month, now.day),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );

    if (date == null || !mounted) return;

    final v = await ask(context, 'Hari libur', ['Keterangan']);

    if (v == null) return;

    await a.holidays.doc(dayKey(date)).set({'name': label(v.first)});

    await load();
  }

  Future<void> toggleDay(int day) async {
    final next = [...weekdays];

    if (next.contains(day)) {
      next.remove(day);
    } else {
      next.add(day);
    }

    if (next.isEmpty) {
      throw StateError('Pilih minimal satu hari aktif.');
    }

    next.sort();

    await a.settings.update({'weekdays': next});

    await load();
  }

  String dayName(int i) =>
      ['Senin', 'Selasa', 'Rabu', 'Kamis', 'Jumat', 'Sabtu', 'Minggu'][i - 1];

  @override
  Widget build(BuildContext context) => PageBody('Akademik', [
    ...feedback,

    Text('Tahun ajaran', style: Theme.of(context).textTheme.titleLarge),

    action('Tambah tahun ajaran', addYear),

    for (final y in years)
      ListTile(
        title: Text(y.id),
        subtitle: Text(y.id == year ? 'Aktif' : 'Tidak aktif'),
        trailing: y.id == year
            ? const Icon(Icons.check_circle, color: brandColor)
            : TextButton(
                onPressed: busy
                    ? null
                    : () => run(() async {
                        final ok = await ask(
                          context,
                          'Aktifkan tahun ${y.id}?',
                          [],
                        );

                        if (ok == null) return;

                        await a.activate(y.id);
                        await load();
                      }),
                child: const Text('Aktifkan'),
              ),
      ),

    if (year != null) ...[
      const Divider(),

      Text('Kelas · $year', style: Theme.of(context).textTheme.titleLarge),

      action('Tambah kelas', addRoom),

      if (rooms.isEmpty) const Text('Belum ada kelas.'),

      for (final r in rooms)
        ExpansionTile(
          title: Text(r.data()['name'] as String),
          subtitle: Text(
            '${r.id} · '
            '${r.data()['active'] == true ? 'Aktif' : 'Arsip'}',
          ),
          children: [
            action('Ubah nama', () => editRoom(r)),
            action(
              r.data()['active'] == true ? 'Arsipkan' : 'Aktifkan',
              () async {
                await r.reference.update({
                  'active': r.data()['active'] != true,
                });

                await load();
              },
            ),
          ],
        ),

      const Divider(),

      Text('Hari sekolah', style: Theme.of(context).textTheme.titleLarge),

      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (var i = 1; i <= 7; i++)
            FilterChip(
              label: Text(dayName(i)),
              selected: weekdays.contains(i),
              onSelected: busy ? null : (_) => run(() => toggleDay(i)),
            ),
        ],
      ),

      Text('Hari libur', style: Theme.of(context).textTheme.titleLarge),

      action('Tambah hari libur', addHoliday),

      for (final h in holidays)
        ListTile(
          title: Text(h.data()['name'] as String),
          subtitle: Text(
            '${h.id.substring(6, 8)}-'
            '${h.id.substring(4, 6)}-'
            '${h.id.substring(0, 4)}',
          ),
          trailing: IconButton(
            tooltip: 'Hapus hari libur',
            onPressed: busy
                ? null
                : () => run(() async {
                    final ok = await ask(context, 'Hapus hari libur?', []);

                    if (ok == null) return;

                    await h.reference.delete();

                    await load();
                  }),
            icon: const Icon(Icons.delete_outline),
          ),
        ),
    ],
  ]);
}
