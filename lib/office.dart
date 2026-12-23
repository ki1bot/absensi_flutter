import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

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

  List<QueryDocumentSnapshot<RowData>> docs = [];
  List<ImportRow>? rows;
  int confirmed = 0;
  String filter = '';

  @override
  void initState() {
    super.initState();
    run(load);
  }

  Future<void> load() async {
    final data = await s.pages(pupils ? s.students : s.members);
    if (mounted) setState(() => docs = data);
  }

  Future<void> pick() async {
    setState(() {
      rows = null;
      confirmed = 0;
    });

    final file = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      withData: true,
    );
    if (file == null) return;

    await load();
    if (!mounted) return;

    final bytes = file.files.single.bytes;
    if (bytes == null) throw StateError('Berkas tidak dapat dibaca.');

    rows = preview(bytes, {for (final d in docs) d.id: d.data()});
  }

  Future<void> commit() async {
    await writeImport(s, rows!, (n) {
      if (mounted) setState(() => confirmed = n);
    });
    if (!mounted) return;

    rows = null;
    message = '$confirmed baris dikonfirmasi server.';
    await load();
  }

  Future<void> card(String n, bool replace) async {
    if (replace) {
      final yes = await ask(
        context,
        'Batalkan kartu lama dan terbitkan kartu baru?',
        [],
      );
      if (yes == null) return;
    }

    final p = await s.issue(n, replace: replace);
    await saveCards([p], 'kartu-$n.pdf');
    await load();
  }

  Future<void> groupCards() async {
    final v = await ask(context, 'Cetak kartu satu kelas', ['Kelas']);
    if (v == null) return;

    final group = label(v.first);
    final data = await s.pages(s.students.where('group', isEqualTo: group));
    final cards = <RowData>[];

    for (final p in data.where((d) => d.data()['active'] == true)) {
      cards.add(await s.issue(p.id));
    }

    await saveCards(cards, 'kartu-${safeName(group)}.pdf');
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

  Future<void> edit(QueryDocumentSnapshot<RowData> p) async {
    final data = p.data();
    final v = await ask(
      context,
      'Edit ${p.id}',
      ['Nama', 'Kelas'],
      initial: [data['name'], data['group']],
    );
    if (v == null) return;

    await p.reference.update({'name': label(v[0]), 'group': label(v[1])});
    await load();
  }

  Future<void> toggle(QueryDocumentSnapshot<RowData> p) async {
    await p.reference.update({'active': p.data()['active'] != true});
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

    if (n != null) await s.children(uid).doc(n).delete();
  }

  @override
  Widget build(BuildContext context) {
    final list = docs.where(
      (d) => [
        d.id,
        d.data()['name'],
        d.data()['group'],
      ].join(' ').toLowerCase().contains(filter.toLowerCase()),
    );
    final imports = rows;

    return PageBody(widget.tab, [
      ...feedback,
      if (pupils) ...[
        action(
          'Simpan templat Excel',
          () => saveBytes(
            'templat-siswa.xlsx',
            workbook([
              ['NIS', 'Nama', 'Kelas'],
            ]),
          ),
        ),
        action('Pilih Excel dan periksa', pick),
        if (imports != null) ...[
          Text(
            [
              for (final k in ['Baru', 'Identik', 'Konflik', 'Tidak valid'])
                '$k: ${imports.where((r) => r.kind == k).length}',
            ].join(' · '),
          ),
          Text('Dikonfirmasi server: $confirmed/${imports.length}'),
          ExpansionTile(
            title: const Text('Rincian baris'),
            children: [
              for (final r in imports)
                ListTile(
                  title: Text('${r.line}. ${r.nis} · ${r.name} · ${r.group}'),
                  subtitle: Text('${r.kind} ${r.reason}'),
                ),
            ],
          ),
          if (imports.isNotEmpty &&
              imports.every((r) => r.kind == 'Baru' || r.kind == 'Identik'))
            action('Konfirmasi impor', commit),
        ],
        action('PDF satu kelas', groupCards),
      ] else ...[
        action('Aktifkan petugas', () => access('gate')),
        action('Aktifkan wali atau tambah anak', () => access('guardian')),
      ],
      action('Muat ulang dari server', load),
      TextField(
        decoration: const InputDecoration(
          labelText: 'Cari nama, ID, atau kelas',
        ),
        onChanged: (v) => setState(() => filter = v),
      ),
      for (final p in list)
        ExpansionTile(
          key: ValueKey(p.id),
          title: Text(p.data()['name']),
          subtitle: Text(
            '${p.id} · ${p.data()['group'] ?? p.data()['role']} · '
            '${p.data()['active'] == true ? 'Aktif' : 'Nonaktif'}',
          ),
          children: [
            if (pupils) ...[
              action('Edit data', () => edit(p)),
              if (p.data()['active'] == true) ...[
                action('Terbitkan atau cetak ulang', () => card(p.id, false)),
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
