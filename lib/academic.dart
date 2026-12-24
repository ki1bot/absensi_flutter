import 'package:material_ui/material_ui.dart';

import 'store.dart';
import 'ui.dart';

class AcademicPage extends StatefulWidget {
  const AcademicPage(this.s, {super.key});
  final School s;
  @override
  State<AcademicPage> createState() => _AcademicPage();
}

class _AcademicPage extends State<AcademicPage> with Task<AcademicPage> {
  School get s => widget.s;
  late RowData config = {...s.info['latest']};
  late List<int> days = List<int>.from(config['weekdays']);
  late String name = s.info['name'],
      operatorName = s.info['operator'],
      start = minuteLabel(config['start']),
      close = minuteLabel(config['close']),
      end = minuteLabel(config['end']),
      grace = config['grace'].toString();
  late String year = config['year'];
  Future<void> save(String op, RowData payload) async {
    final result = await s.call(op, payload);
    await s.refresh();
    year = s.info['latest']['year'];
    message = result['from'] == null
        ? 'Perubahan disimpan.'
        : 'Berlaku mulai ${dateLabel(result["from"])}.';
  }

  Future<void> room([RowData? old]) async {
    final values = await ask(
      context,
      old == null ? 'Kelas baru' : 'Ubah kelas',
      [if (old == null) 'Kode kelas', 'Nama kelas'],
      initial: old == null ? [] : [old['name']],
    );
    if (values == null) return;
    final code = old?['group'] ?? values.first.toUpperCase();
    if (old == null &&
        s.rooms.any((r) => r['group'] == code && r['year'] == year)) {
      throw const Failure('Kode kelas sudah terdaftar.');
    }
    await save('room', {
      'year': year,
      'group': code,
      'name': values.last,
      'active': old?['active'] ?? true,
    });
  }

  @override
  Widget build(BuildContext context) => PageBody('Akademik', [
    ...feedback,
    heading('Tahun ajaran'),
    Text(year == '' ? 'Belum diatur' : 'Pilihan terbaru · $year'),
    action('Tambah atau aktifkan tahun', () async {
      final v = await ask(context, 'Aktifkan tahun ajaran', [
        'Tahun awal, misalnya 2026',
      ]);
      if (v != null) await save('year', {'start': int.tryParse(v.first)});
    }),
    for (final y in s.info['years'])
      if (y != year)
        action(
          'Aktifkan $y',
          () => save('year', {'start': int.parse(y.substring(0, 4))}),
        ),
    if (year != '') ...[
      heading('Kelas · $year'),
      primary('Tambah kelas', room),
      for (final r in s.rooms)
        if (r['year'] == year)
          ExpansionTile(
            title: Text('${r["group"]} · ${r["name"]}'),
            subtitle: Text(r['active'] ? 'Aktif' : 'Arsip'),
            children: [
              action('Ubah nama', () => room(r)),
              action(
                r['active'] ? 'Arsipkan' : 'Aktifkan',
                () => save('room', {...r, 'active': !r['active']}),
              ),
            ],
          ),
    ],
    heading('Hari libur'),
    action('Tambah hari libur', () async {
      final day = await pickDay(context, s.today, s.today, future: true);
      if (day == null || !context.mounted) return;
      final v = await ask(context, 'Hari libur', ['Keterangan']);
      if (v != null) await save('holiday', {'day': day, 'name': v.first});
    }),
    for (final h in rows(s.info['holidays']))
      line(
        h['name'],
        dateLabel(h['day']),
        tap: () => run(() async {
          if (await ask(context, 'Hapus hari libur?', []) != null) {
            await save('holiday', {'day': h['day'], 'remove': true});
          }
        }),
      ),
    heading('Profil dan jadwal'),
    const Text(
      'Perubahan berlaku besok jika sudah ada catatan atau sesi ditutup manual.',
    ),
    field('Nama sekolah', (v) => name = v, initial: name),
    field('Administrator', (v) => operatorName = v, initial: operatorName),
    select(
      'Zona waktu',
      {'7': 'WIB · Jakarta', '8': 'WITA · Makassar', '9': 'WIT · Jayapura'},
      config['zone'].toString(),
      (v) => setState(() => config['zone'] = int.parse(v)),
    ),
    field('Jam masuk', (v) => start = v, initial: start),
    field(
      'Toleransi (menit)',
      (v) => grace = v,
      initial: grace,
      type: TextInputType.number,
    ),
    field('Penutupan masuk', (v) => close = v, initial: close),
    field('Jam pulang', (v) => end = v, initial: end),
    Wrap(
      spacing: 8,
      children: [
        for (final (i, day) in [
          'Sen',
          'Sel',
          'Rab',
          'Kam',
          'Jum',
          'Sab',
          'Min',
        ].indexed)
          FilterChip(
            label: Text(day),
            selected: days.contains(i + 1),
            onSelected: (selected) => setState(() {
              if (selected) {
                days.add(i + 1);
              } else {
                days.remove(i + 1);
              }
            }),
          ),
      ],
    ),
    ...feedback,
    primary(
      'Simpan jadwal',
      () => save('settings', {
        'name': name,
        'operator': operatorName,
        'zone': config['zone'],
        'weekdays': days,
        'start': minutes(start),
        'close': minutes(close),
        'end': minutes(end),
        'grace': int.tryParse(grace),
      }),
    ),
  ]);
}

class Members extends StatefulWidget {
  const Members(this.s, {this.student, super.key});
  final School s;
  final RowData? student;
  @override
  State<Members> createState() => _Members();
}

class _Members extends State<Members> with Task<Members> {
  List<RowData> members = [], invitations = [];
  School get s => widget.s;
  @override
  void initState() {
    super.initState();
    run(load);
  }

  Future<void> load() async {
    members = rows((await s.call('members'))['items']);
    invitations = rows((await s.call('invitations'))['items']);
  }

  Future<void> edit([RowData? member]) async {
    await visit(
      context,
      Invitation(s, member: member, student: widget.student),
    );
    await load();
  }

  Future<void> change(RowData m, RowData patch) async {
    if (await ask(context, 'Ubah akses ${m["name"]}?', []) == null) return;
    await s.call('member', {'uid': m['id'], ...patch});
    await load();
  }

  @override
  Widget build(BuildContext context) {
    final pupil = widget.student;
    return PageBody(pupil == null ? 'Pengguna' : 'Wali siswa', [
      ...feedback,
      primary(pupil == null ? 'Undang pengguna' : 'Undang wali', edit),
      if (pupil == null && invitations.isNotEmpty) ...[
        heading('Undangan tertunda'),
        for (final inv in invitations)
          line(
            inv['name'],
            roles[inv['role']]!,
            tap: () => run(() async {
              if (await ask(context, 'Batalkan undangan?', []) != null) {
                await s.call('cancelInvite', {'id': inv['id']});
                await load();
              }
            }),
          ),
      ],
      heading('Anggota'),
      for (final m in members)
        if (pupil == null || (m['children'] as List).contains(pupil['nis']))
          ExpansionTile(
            title: Text(m['name']),
            subtitle: Text(
              '${roles[m["role"]]} · ${m["active"] ? "Aktif" : "Nonaktif"}',
            ),
            children: [
              if (m['owner'])
                const Text('Pendiri sekolah')
              else ...[
                if (m['role'] != 'guardian')
                  action('Ubah hak akses', () => edit(m)),
                for (final n in m['children'])
                  if (pupil == null || pupil['nis'] == n)
                    action(
                      'Cabut akses NIS $n',
                      () => change(m, {'unlink': n}),
                    ),
                if (pupil == null)
                  action(
                    m['active'] ? 'Nonaktifkan' : 'Aktifkan',
                    () => change(m, {'active': !m['active']}),
                  ),
              ],
            ],
          ),
    ]);
  }
}

class Invitation extends StatefulWidget {
  const Invitation(this.s, {this.member, this.student, super.key});
  final School s;
  final RowData? member, student;
  @override
  State<Invitation> createState() => _Invitation();
}

class _Invitation extends State<Invitation> with Task<Invitation> {
  late String role =
      widget.member?['role'] ?? (widget.student == null ? 'gate' : 'guardian');
  late String email = widget.student?['parent'] ?? '',
      nis = widget.student?['nis'] ?? '';
  String name = '';
  late bool scan = widget.member?['scan'] ?? false,
      correct = widget.member?['correct'] ?? false;
  late Set<String> rooms = Set<String>.from(widget.member?['classes'] ?? []);
  @override
  Widget build(BuildContext context) {
    final edit = widget.member != null;
    return PageBody(edit ? 'Hak akses' : 'Undangan', [
      if (!edit) ...[
        field('Nama pengguna', (v) => name = v.trim()),
        field(
          'Email',
          (v) => email = v.trim(),
          initial: email,
          type: TextInputType.emailAddress,
        ),
      ] else
        heading(widget.member!['name']),
      if (widget.student == null)
        select(
          'Peran',
          {
            for (final e in roles.entries)
              if (e.key != 'super' && (!edit || e.key != 'guardian'))
                e.key: e.value,
          },
          role,
          (v) => setState(() => role = v),
        ),
      if (role == 'guardian')
        field('NIS anak', (v) => nis = v.trim(), initial: nis),
      if (role == 'teacher') ...[
        heading('Kelas guru'),
        for (final r in widget.s.rooms)
          Builder(
            builder: (_) {
              final key = '${r["year"]}/${r["group"]}';
              return CheckboxListTile(
                title: Text(key),
                value: rooms.contains(key),
                onChanged: (v) => setState(() {
                  if (v!) {
                    rooms.add(key);
                  } else {
                    rooms.remove(key);
                  }
                }),
              );
            },
          ),
        SwitchListTile(
          value: scan,
          onChanged: (v) => setState(() => scan = v),
          title: const Text('Izinkan pemindaian'),
        ),
        SwitchListTile(
          value: correct,
          onChanged: (v) => setState(() => correct = v),
          title: const Text('Izinkan koreksi'),
        ),
      ],
      ...feedback,
      primary(edit ? 'Simpan akses' : 'Kirim undangan', () async {
        if (role == 'admin' &&
            await ask(context, 'Berikan akses penuh admin sekolah?', []) ==
                null) {
          return;
        }
        final res = await widget.s.call(edit ? 'member' : 'invite', {
          'uid': widget.member?['id'],
          'name': name,
          'email': email,
          'role': role,
          'nis': nis,
          'scan': scan,
          'correct': correct,
          'classes': rooms.toList(),
        });
        if (edit) {
          if (context.mounted) Navigator.pop(context);
          return;
        }
        message = res['sent']
            ? 'Undangan terkirim. Berlaku selama 48 jam.'
            : 'Email gagal dikirim. Berikan kode ini langsung kepada pemilik email terverifikasi.\n${res["code"]}';
      }),
    ]);
  }
}
