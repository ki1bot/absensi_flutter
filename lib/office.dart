import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'academic.dart';
import 'documents.dart';
import 'store.dart';
import 'ui.dart';

class Office extends StatefulWidget {
  const Office(this.s, this.tab, {super.key});

  final School s;
  final String tab;

  @override
  State<Office> createState() => _Office();
}

class _Office extends State<Office> with Task<Office> {
  School get s => widget.s;

  bool get pupils => widget.tab == 'Siswa';

  late final academic = Academic(s);

  List<QueryDocumentSnapshot<RowData>> docs = [];

  List<ImportRow>? rows;

  String? importYear;

  int confirmed = 0;

  String filter = '';
  String statusFilter = 'Semua';
  String? classFilter;

  @override
  void initState() {
    super.initState();
    run(load);
  }

  Future<void> load() async {
    final data = await s.pages(pupils ? s.students : s.members);

    if (mounted) {
      setState(() => docs = data);
    }
  }

  Future<String> requireYear() async {
    final year = await academic.activeYear();

    if (year == null) {
      throw StateError('Aktifkan tahun ajaran di menu Akademik.');
    }

    return year;
  }

  Future<String?> chooseClass(String year) async {
    final classes = await academic.available(year);

    if (classes.isEmpty) {
      throw StateError('Tambahkan kelas aktif terlebih dahulu.');
    }

    if (!mounted) return null;

    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Pilih kelas aktif'),
        children: [
          for (final c in classes.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, c.key),
              child: Text('${c.key} · ${c.value['name']}'),
            ),
        ],
      ),
    );
  }

  Future<void> studentForm([QueryDocumentSnapshot<RowData>? p]) async {
    final year = await requireYear();
    final group = await chooseClass(year);

    if (group == null || !mounted) return;

    final profile = p == null
        ? null
        : (await academic.profiles.doc(p.id).get(server)).data();

    if (!mounted) return;

    final data = p?.data();

    final v = await ask(
      context,
      p == null ? 'Tambah siswa · $group' : 'Ubah siswa · $group',
      [
        if (p == null) 'NIS',
        'Nama lengkap',
        'NISN (opsional)',
        'Jenis kelamin L/P (opsional)',
      ],
      initial: [
        if (p == null) '',
        data?['name'] as String? ?? '',
        profile?['nisn'] as String? ?? '',
        profile?['gender'] as String? ?? '',
      ],
    );

    if (v == null) return;

    final i = p == null ? 1 : 0;

    await academic.saveStudent(
      nis: p?.id ?? v.first,
      name: v[i],
      year: year,
      group: group,
      nisn: v[i + 1],
      gender: v[i + 2].toUpperCase(),
      create: p == null,
    );

    await load();
  }

  Future<void> pick() async {
    rows = null;
    confirmed = 0;
    importYear = null;

    final year = await requireYear();

    final classes = await academic.available(year);

    if (classes.isEmpty) {
      throw StateError('Belum ada kelas aktif.');
    }

    final file = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      withData: true,
    );

    if (file == null) return;

    await load();

    if (!mounted) return;

    final bytes = file.files.single.bytes;

    if (bytes == null) {
      throw StateError('Berkas tidak dapat dibaca.');
    }

    final existing = {for (final d in docs) d.id: d.data()};

    rows = preview(bytes, existing).map((r) {
      final oldYear = existing[r.nis]?['year'];

      if (r.kind != 'Tidak valid' && !classes.containsKey(r.group)) {
        return (
          line: r.line,
          nis: r.nis,
          name: r.name,
          group: r.group,
          kind: 'Tidak valid',
          reason: 'Kode kelas tidak aktif pada $year.',
        );
      }

      if (r.kind == 'Identik' && oldYear != null && oldYear != year) {
        return (
          line: r.line,
          nis: r.nis,
          name: r.name,
          group: r.group,
          kind: 'Konflik',
          reason: 'Pindahkan siswa melalui Ubah data.',
        );
      }

      return r;
    }).toList();

    importYear = year;
  }

  Future<void> commit() async {
    await academic.importStudents(importYear!, rows!, (n) {
      if (mounted) {
        setState(() => confirmed = n);
      }
    });

    if (!mounted) return;

    rows = null;

    message = '$confirmed baris dikonfirmasi server.';

    await load();
  }

  Future<void> card(String n, bool replace) async {
    if (replace) {
      final yes = await ask(context, 'Ganti dan nonaktifkan kartu lama?', []);

      if (yes == null) return;
    }

    final p = await s.issue(n, replace: replace);

    await saveCards([p], 'kartu-$n.pdf');

    await load();
  }

  Future<void> groupCards() async {
    final year = await requireYear();

    final group = await chooseClass(year);

    if (group == null) return;

    final data = await s.pages(s.students.where('group', isEqualTo: group));

    final cards = <RowData>[];

    for (final p in data.where(
      (d) => d.data()['active'] == true && d.data()['year'] == year,
    )) {
      cards.add(await s.issue(p.id));
    }

    await saveCards(cards, 'kartu-$year-${safeName(group)}.pdf');

    await load();
  }

  Future<void> access(String role) async {
    final v = await ask(
      context,
      'Aktifkan ${role == 'gate' ? 'petugas' : 'wali'}',
      [
        'UID yang sudah diverifikasi bersama pemilik',
        'Nama',
        if (role == 'guardian') 'NIS anak',
      ],
    );

    if (v == null) return;

    await s.grant(v[0], v[1], role, role == 'guardian' ? v[2] : '');

    await load();
  }

  Future<void> toggle(QueryDocumentSnapshot<RowData> p) async {
    final active = p.data()['active'] == true;

    final ok = await ask(
      context,
      active ? 'Nonaktifkan pengguna ini?' : 'Aktifkan kembali?',
      [],
    );

    if (ok == null) return;

    await p.reference.update({'active': !active});

    await load();
  }

  Future<void> unlink(String uid) async {
    final links = await s.pages(s.children(uid));

    if (!mounted) return;

    final n = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(
          links.isEmpty ? 'Belum ada tautan' : 'Pilih tautan untuk dicabut',
        ),
        children: [
          for (final d in links)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, d.id),
              child: Text('${d.id} · ${d.data()['name']}'),
            ),
        ],
      ),
    );

    if (n != null) {
      await s.children(uid).doc(n).delete();
    }
  }

  @override
  Widget build(BuildContext context) {
    final groups =
        docs
            .map((d) => d.data()['group'] as String?)
            .whereType<String>()
            .toSet()
            .toList()
          ..sort();

    final list = docs.where((d) {
      final data = d.data();

      final match = [
        d.id,
        data['name'],
        data['group'],
        data['year'],
      ].join(' ').toLowerCase().contains(filter.toLowerCase());

      return match &&
          (classFilter == null || data['group'] == classFilter) &&
          (statusFilter == 'Semua' ||
              (data['active'] == true) == (statusFilter == 'Aktif'));
    }).toList();

    final imports = rows;

    return PageBody(widget.tab, [
      ...feedback,

      if (pupils) ...[
        FilledButton.icon(
          onPressed: busy ? null : () => run(() => studentForm()),
          icon: const Icon(Icons.person_add_outlined),
          label: const Text('Tambah siswa'),
        ),

        action('Impor Excel', pick),

        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            action(
              'Templat Excel',
              () => saveBytes(
                'templat-siswa.xlsx',
                workbook([
                  ['NIS', 'Nama', 'Kelas'],
                ]),
              ),
            ),

            action('Kartu satu kelas', groupCards),
          ],
        ),

        if (imports != null)
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Impor $importYear'),

                Text(
                  '${imports.length} baris · '
                  '$confirmed dikonfirmasi',
                ),

                for (final k in ['Baru', 'Identik', 'Konflik', 'Tidak valid'])
                  Text('$k: ${imports.where((r) => r.kind == k).length}'),

                ExpansionTile(
                  title: const Text('Rincian'),
                  children: [
                    for (final r in imports.take(50))
                      ListTile(
                        title: Text('${r.nis} · ${r.name}'),
                        subtitle: Text(
                          '${r.group} · '
                          '${r.kind} ${r.reason}',
                        ),
                      ),

                    if (imports.length > 50)
                      const Text('50 baris pertama ditampilkan.'),
                  ],
                ),

                action(
                  'Ekspor rincian validasi',
                  () => saveBytes(
                    'validasi.xlsx',
                    workbook([
                      ['Baris', 'NIS', 'Nama', 'Kelas', 'Status', 'Keterangan'],
                      for (final r in imports)
                        ['${r.line}', r.nis, r.name, r.group, r.kind, r.reason],
                    ]),
                  ),
                ),

                if (imports.isNotEmpty &&
                    imports.every((r) => ['Baru', 'Identik'].contains(r.kind)))
                  action('Konfirmasi impor', commit),
              ],
            ),
          ),
      ] else ...[
        action('Aktifkan petugas', () => access('gate')),

        action('Aktifkan wali atau tambah anak', () => access('guardian')),
      ],

      TextField(
        decoration: const InputDecoration(
          prefixIcon: Icon(Icons.search),
          labelText: 'Cari nama atau ID',
        ),
        onChanged: (v) => setState(() => filter = v),
      ),

      if (pupils)
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Semua kelas'),
              selected: classFilter == null,
              onSelected: (_) => setState(() => classFilter = null),
            ),

            for (final c in groups)
              ChoiceChip(
                label: Text(c),
                selected: classFilter == c,
                onSelected: (_) => setState(() => classFilter = c),
              ),
          ],
        ),

      Wrap(
        spacing: 8,
        children: [
          for (final value in ['Semua', 'Aktif', 'Nonaktif'])
            ChoiceChip(
              label: Text(value),
              selected: statusFilter == value,
              onSelected: (_) => setState(() => statusFilter = value),
            ),
        ],
      ),

      Row(
        children: [
          Expanded(child: Text('${list.length} data')),

          IconButton(
            tooltip: 'Muat ulang',
            onPressed: busy ? null : () => run(load),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),

      for (final p in list)
        ExpansionTile(
          key: ValueKey(p.id),

          title: Text(p.data()['name'] as String),

          subtitle: Text(
            '${p.id} · '
            '${p.data()['group'] ?? p.data()['role']} · '
            '${p.data()['active'] == true ? 'Aktif' : 'Nonaktif'}'
            '${pupils ? ' · ${p.data()['year'] ?? 'Belum dimigrasi'}' : ''}',
          ),

          children: [
            if (pupils) ...[
              action('Ubah data / pindah kelas', () => studentForm(p)),

              if (p.data()['active'] == true) ...[
                action('Terbitkan atau cetak kartu', () => card(p.id, false)),

                if (p.data()['token'] != null)
                  action('Ganti kartu', () => card(p.id, true)),
              ],
            ],

            if (pupils || p.id != s.root.id)
              action(
                p.data()['active'] == true ? 'Nonaktifkan' : 'Aktifkan kembali',
                () => toggle(p),
              ),

            if (!pupils && p.data()['role'] == 'guardian')
              action('Cabut tautan anak', () => unlink(p.id)),
          ],
        ),
    ]);
  }
}

String safeName(String value) =>
    value.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');
