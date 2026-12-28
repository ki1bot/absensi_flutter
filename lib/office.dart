import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:file_picker/file_picker.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'attendance.dart';
import 'academic.dart';
import 'documents.dart';
import 'store.dart';
import 'ui.dart';

class Students extends StatefulWidget {
  const Students(this.s, {super.key});
  final School s;
  @override
  State<Students> createState() => _Students();
}

class _Students extends State<Students> with Task<Students> {
  School get s => widget.s;
  String query = '', group = '', status = '';
  List<RowData> people = [];
  int limit = 50;
  @override
  void initState() {
    super.initState();
    run(load);
  }

  Future<void> load() async {
    people = [];
    await s.refresh();
    people = await s.students();
    people.sort((a, b) => a['name'].compareTo(b['name']));
  }

  List<RowData> filtered() => people
      .where(
        (p) =>
            (group == '' || p['group'] == group) &&
            (status == '' || p['active'].toString() == status) &&
            '${p['name']} ${p['nis']}'.toLowerCase().contains(query),
      )
      .toList();
  Future<void> open(Widget page) async {
    await visit(context, page);
    if (mounted) await load();
  }

  Future<void> save(bool printNow) async {
    await load();
    final cards = filtered()
        .where((p) => p['active'] && p['token'] != null)
        .toList();
    if (!mounted ||
        await ask(
              context,
              '${printNow ? 'Cetak' : 'Simpan'} ${cards.length} kartu? Jaga kerahasiaan berkas.',
              [],
            ) ==
            null) {
      return;
    }
    await saveCards(cards, 'Kartu-${s.today}.pdf', printNow: printNow);
    message = 'Kartu selesai diproses.';
  }

  @override
  Widget build(BuildContext context) {
    final list = filtered();
    return PageBody(
      'Siswa',
      [
        ...feedback,
        if (s.admin) ...[
          primary('Tambah siswa', () => open(StudentForm(s))),
          action('Impor Excel', () => open(ImportPage(s))),
        ],
        field(
          'Cari nama atau NIS',
          (v) => setState(() => query = v.trim().toLowerCase()),
        ),
        select(
          'Kelas',
          {
            '': 'Semua kelas',
            for (final r in s.rooms) r['group'] as String: r['group'] as String,
          },
          group,
          (v) => setState(() => group = v),
        ),
        select(
          'Status',
          {'': 'Semua status', 'true': 'Aktif', 'false': 'Arsip'},
          status,
          (v) => setState(() => status = v),
        ),
        if (s.admin && list.isNotEmpty)
          ExpansionTile(
            title: const Text('Kartu QR sesuai filter'),
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  action('Simpan PDF', () => save(false)),
                  const SizedBox(height: 8),
                  action('Cetak kartu', () => save(true)),
                ],
              ),
            ],
          ),
        heading('${list.length} siswa'),
        if (!busy && list.isEmpty)
          const InlineNotice(
            'Tidak ada siswa yang sesuai.',
            icon: Icons.search_off_outlined,
          ),
        for (final p in list.take(limit))
          line(
            p['name'],
            '${p["nis"]} · ${p["group"]} · ${p["active"] ? 'Aktif' : 'Arsip'}',
            tap: () => run(
              () => open(
                s.admin
                    ? StudentForm(s, p: p)
                    : Report(s, nis: p['nis'], period: true),
              ),
            ),
          ),
        if (list.length > limit)
          action('Tampilkan lagi', () async {
            limit += 50;
          }),
      ],
      actions: [
        IconButton(
          tooltip: 'Muat ulang',
          onPressed: busy ? null : () => run(load),
          icon: const Icon(Icons.refresh),
        ),
      ],
    );
  }
}

class StudentForm extends StatefulWidget {
  const StudentForm(this.s, {this.p, super.key});
  final School s;
  final RowData? p;
  @override
  State<StudentForm> createState() => _StudentForm();
}

class _StudentForm extends State<StudentForm> with Task<StudentForm> {
  School get s => widget.s;
  late final p = widget.p;
  late String name = p?['name'] ?? '',
      nis = p?['nis'] ?? '',
      nisn = p?['nisn'] ?? '',
      group = p?['group'] ?? '',
      gender = p?['gender'] ?? '',
      parent = p?['parent'] ?? '';
  late bool active = p?['active'] ?? true;
  Future<void> card(String kind) async {
    if (await ask(
          context,
          kind == 'replace'
              ? 'Terbitkan QR baru dan batalkan kartu lama?'
              : 'Cabut kartu ini?',
          [],
        ) ==
        null) {
      return;
    }
    await s.call('card', {'kind': kind, 'nis': nis, 'rev': p!['rev']});
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final year = s.info['current']['year'];
    final rooms = {
      for (final r in s.rooms)
        if (r['active'] && r['year'] == year)
          r['group'] as String: '${r["group"]} · ${r["name"]}',
    };
    return PageBody(p == null ? 'Tambah siswa' : 'Detail siswa', [
      Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (p == null)
              field('NIS', (v) => nis = v.trim(), type: TextInputType.number)
            else
              heading('NIS $nis'),
            const SizedBox(height: 16),
            field('Nama lengkap', (v) => name = v.trim(), initial: name),
            const SizedBox(height: 16),
            field('NISN (opsional)', (v) => nisn = v.trim(), initial: nisn),
            const SizedBox(height: 16),
            select(
              'Jenis kelamin',
              {'': 'Tidak diisi', 'L': 'Laki-laki', 'P': 'Perempuan'},
              gender,
              (v) => setState(() => gender = v),
            ),
            const SizedBox(height: 16),
            if (rooms.isEmpty)
              const InlineNotice(
                'Aktifkan tahun ajaran dan kelas di menu Akademik.',
                tone: NoticeTone.warning,
              )
            else
              select(
                'Kelas · $year',
                rooms,
                group,
                (v) => setState(() => group = v),
              ),
            const SizedBox(height: 16),
            field(
              'Email wali (opsional)',
              (v) => parent = v.trim(),
              initial: parent,
            ),
            if (p != null) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: active,
                onChanged: (v) => setState(() => active = v),
                title: const Text('Siswa aktif'),
              ),
            ],
            for (final widget in feedback)
              Padding(padding: const EdgeInsets.only(top: 12), child: widget),
            const SizedBox(height: 20),
            primary('Simpan siswa', () async {
              if (!rooms.containsKey(group)) {
                throw const Failure('Pilih kelas aktif.');
              }
              if (!active &&
                  p?['active'] == true &&
                  await ask(context, 'Arsipkan siswa dan cabut kartu?', []) ==
                      null) {
                return;
              }
              await s.call(p == null ? 'import' : 'edit', {
                'single': true,
                'rev': p?['rev'],
                'year': year,
                'active': active,
                'rows': [
                  {
                    'name': name,
                    'nis': nis,
                    'group': group,
                    'nisn': nisn,
                    'gender': gender,
                    'parent': parent,
                  },
                ],
              });
              if (context.mounted) Navigator.pop(context);
            }),
          ],
        ),
      ),
      if (p != null) ...[
        action(
          'Riwayat absensi',
          () => visit(context, Report(s, nis: nis, period: true)),
        ),
        action(
          'Wali dan undangan',
          () => visit(context, Members(s, student: p)),
        ),
        if (p!['active'])
          Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                heading('Kartu QR'),
                const SizedBox(height: 12),
                if (p!['token'] != null) ...[
                  Center(
                    child: QrImageView(
                      data: p!['token'],
                      size: 208,
                      backgroundColor: Colors.white,
                      semanticsLabel: 'Kartu siswa $nis',
                    ),
                  ),
                  const SizedBox(height: 16),
                  action('Simpan PDF kartu', () async {
                    final current = (await s.students()).firstWhere(
                      (e) => e['nis'] == nis,
                    );
                    if (current['token'] != p!['token']) {
                      throw const Failure('Kartu berubah. Muat ulang siswa.');
                    }
                    await saveCards([current], 'Kartu.pdf');
                  }),
                  const SizedBox(height: 8),
                  action('Cabut kartu', () => card('revoke')),
                  const SizedBox(height: 8),
                ],
                action('Terbitkan QR baru', () => card('replace')),
              ],
            ),
          ),
      ],
    ]);
  }
}

const template = ['NIS', 'NISN', 'Nama Siswa', 'Kelas', 'Email Orang Tua'];

class ImportPage extends StatefulWidget {
  const ImportPage(this.s, {super.key});
  final School s;
  @override
  State<ImportPage> createState() => _ImportPage();
}

class _ImportPage extends State<ImportPage> with Task<ImportPage> {
  List<ImportRow> previewRows = [];
  int done = 0, limit = 50;
  String year = '', summary = '';
  School get s => widget.s;
  Future<void> pick() async {
    final picked = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['xlsx'],
      withData: true,
    );
    if (picked == null) return;
    final f = picked.files.single;
    previewRows = [];
    done = 0;
    summary = '';
    if (f.size > 5 * 1024 * 1024 ||
        !f.name.toLowerCase().endsWith('.xlsx') ||
        f.bytes == null) {
      throw const Failure('Pilih berkas .xlsx maksimal 5 MB.');
    }
    await s.refresh();
    year = s.info['current']['year'];
    final groups = {
      for (final r in s.rooms)
        if (r['year'] == year && r['active']) r['group'] as String,
    };
    if (groups.isEmpty) {
      throw const Failure('Siapkan tahun ajaran dan kelas aktif dahulu.');
    }
    final existing = {
      for (final p in await s.students()) p['nis'] as String: p,
    };
    final bytes = f.bytes!;
    try {
      previewRows = await IsolatePreview.read(bytes, existing, groups, year);
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const Failure(
        'Berkas rusak atau bukan XLSX yang didukung. Gunakan templat.',
      );
    }
    if (previewRows.isEmpty) {
      throw const Failure('Tidak ada data pada lembar pertama.');
    }
  }

  Future<void> save() async {
    if (await ask(
          context,
          'Impor ${previewRows.length} baris ke $year? Pastikan sekolah berwenang mengolah data ini.',
          [],
        ) ==
        null) {
      return;
    }
    var created = 0;
    done = 0;
    while (done < previewRows.length) {
      final chunk = previewRows.skip(done).take(125).toList();
      final result = await s.call('import', {
        'year': year,
        'rows': [
          for (final r in chunk)
            {
              'name': r.name,
              'group': r.group,
              'nis': r.nis,
              'nisn': r.nisn,
              'parent': r.parent,
            },
        ],
      });
      created += result['created'] as int;
      done += chunk.length;
      if (mounted) setState(() {});
    }
    summary =
        '$done baris diproses · $created siswa baru · ${done - created} identik. Kartu aktif tersedia di menu Siswa. Undang wali setelah memeriksa email.';
  }

  @override
  Widget build(BuildContext context) {
    final invalid = previewRows.where((r) => r.reason.isNotEmpty).toList();
    return PageBody('Impor siswa', [
      const Text(
        'Isi NIS dan NISN sebagai teks agar nol awal tersimpan. Gunakan kode kelas aktif. NISN dan email wali boleh kosong.',
      ),
      action(
        'Unduh templat',
        () => saveBytes('Templat-siswa.xlsx', workbook([template])),
      ),
      primary('Pilih berkas Excel', pick),
      ...feedback,
      if (done > 0 && summary.isEmpty)
        InlineNotice(
          '$done baris dikonfirmasi. Jika terputus, ulangi berkas yang sama.',
          live: true,
        ),
      if (summary.isNotEmpty)
        InlineNotice(summary, tone: NoticeTone.success, live: true)
      else if (previewRows.isNotEmpty) ...[
        heading(
          '${previewRows.length - invalid.length} valid · ${invalid.length} bermasalah',
        ),
        if (invalid.isEmpty)
          primary('Konfirmasi impor', save)
        else
          action(
            'Unduh laporan kesalahan',
            () => saveBytes(
              'Kesalahan.xlsx',
              workbook([
                ['Baris', 'NIS', 'Masalah'],
                for (final r in invalid) ['${r.line}', r.nis, r.reason],
              ]),
            ),
          ),
        for (final r in previewRows.take(limit))
          line(
            '${r.line}. ${r.name} · ${r.group}',
            '${r.nis} · ${r.kind} ${r.reason}',
          ),
        if (limit < previewRows.length)
          action('Tampilkan lagi', () async {
            limit += 50;
          }),
      ],
    ]);
  }
}

class IsolatePreview {
  static Future<List<ImportRow>> read(
    Uint8List bytes,
    Map<String, RowData> existing,
    Set<String> groups,
    String year,
  ) => compute(
    (Uint8List data) => preview(data, existing, groups: groups, year: year),
    bytes,
  );
}
