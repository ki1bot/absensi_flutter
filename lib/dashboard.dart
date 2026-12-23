import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

import 'academic.dart';
import 'attendance.dart';
import 'office.dart';
import 'store.dart';
import 'ui.dart';

class Home extends StatefulWidget {
  const Home(this.s, this.role, {super.key, required this.changeSchool});

  final School s;
  final String role;
  final Future<void> Function() changeSchool;

  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> with Task<Home> {
  int index = 0;

  String schoolName = 'Sekolah';

  DateTime? date;

  int? totalStudents;
  int? recorded;
  int? late;
  int? pending;

  bool? sessionOpen;

  List<RowData> recent = [];

  School get s => widget.s;

  bool get admin => widget.role == 'admin';
  bool get officer => widget.role == 'gate';
  bool get guardian => widget.role == 'guardian';

  String get roleName => admin
      ? 'Administrator'
      : officer
      ? 'Petugas absensi'
      : 'Orang tua / wali';

  @override
  void initState() {
    super.initState();
    run(load);
  }

  Future<void> load() async {
    if (!mounted) return;

    setState(() {
      date = null;
      totalStudents = null;
      recorded = null;
      late = null;
      pending = null;
      sessionOpen = null;
      recent = [];
    });

    final school = (await s.root.get(server)).data();

    if (school == null) {
      throw StateError('Sekolah tidak ditemukan.');
    }

    if (!mounted) return;

    setState(() {
      schoolName = school['name'] as String;
    });

    if (guardian) return;

    final day = await s.today();

    final session = (await s.day(day).get(server)).data();

    if (admin) {
      final pupils = await s.pages(s.students.where('active', isEqualTo: true));

      final entries = (await s.pages(s.day(day).collection('entries')))
          .map((d) => d.data())
          .toList();

      entries.sort(
        (a, b) => (b['at'] as Timestamp).compareTo(a['at'] as Timestamp),
      );

      final ids = entries.map((e) => e['nis']).toSet();

      if (!mounted) return;

      setState(() {
        totalStudents = pupils.length;

        recorded = entries.length;

        late = entries.where((e) => !timely(e['at'], e['cut'])).length;

        pending = pupils.where((p) => !ids.contains(p.id)).length;

        recent = entries.take(5).toList();
      });
    }

    if (mounted) {
      setState(() {
        date = day;
        sessionOpen = session?['open'] == true;
      });
    }
  }

  Future<void> visit(Widget page) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));

    if (mounted) {
      await load();
    }
  }

  Future<void> editSchedule() async {
    final data = (await s.root.get(server)).data();

    if (data == null || !mounted) return;

    final v = await ask(
      context,
      'Jam masuk sesi baru',
      ['Jam masuk (HH:MM)'],
      initial: [minuteLabel(data['minutes'] as int)],
    );

    if (v == null) return;

    await s.root.update({'minutes': minutes(v.first)});

    message = 'Jam masuk disimpan.';

    await load();
  }

  Future<void> changeSession() async {
    final open = sessionOpen != true;

    if (!open) {
      final ok = await ask(context, 'Tutup sesi masuk hari ini?', []);

      if (ok == null) return;
    }

    await s.session(open);
    await load();
  }

  Widget metric(String title, int? value) => Expanded(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.bodySmall),

          const SizedBox(height: 6),

          Text(
            value == null ? '—' : '$value',
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    ),
  );

  Widget stats() => Panel(
    padding: 0,
    child: Column(
      children: [
        Row(
          children: [
            metric('Siswa aktif', totalStudents),
            metric('Masuk tercatat', recorded),
          ],
        ),

        const Divider(),

        Row(
          children: [
            metric('Terlambat', late),
            metric('Aktif belum masuk', pending),
          ],
        ),
      ],
    ),
  );

  Widget session() => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Absensi masuk', style: Theme.of(context).textTheme.titleMedium),

        const SizedBox(height: 8),

        Text(
          sessionOpen == null
              ? 'Menunggu konfirmasi server'
              : sessionOpen!
              ? 'Sesi terbuka'
              : 'Sesi tertutup',
        ),

        const SizedBox(height: 16),

        FilledButton.icon(
          onPressed: busy || sessionOpen != true
              ? null
              : () => run(() => visit(Gate(s, schoolName))),
          icon: const Icon(Icons.qr_code_scanner),
          label: const Text('Pindai QR'),
        ),

        if (admin && sessionOpen != null) ...[
          const SizedBox(height: 8),

          action(sessionOpen! ? 'Tutup sesi' : 'Buka sesi', changeSession),
        ],
      ],
    ),
  );

  Widget tile(IconData icon, String text, Future<void> Function() work) =>
      ListTile(
        leading: Icon(icon, color: brandColor),
        title: Text(text),
        trailing: const Icon(Icons.chevron_right),
        enabled: !busy,
        onTap: busy ? null : () => run(work),
      );

  List<Widget> overview() => [
    Text(
      schoolName,
      style: Theme.of(context).textTheme.headlineSmall
          ?.copyWith(fontWeight: FontWeight.w700),
    ),

    Text(date == null ? roleName : '${dateLabel(date!)} WIB'),

    if (admin) stats(),

    if (admin || officer) session(),

    if (guardian)
      Panel(
        padding: 0,
        child: tile(
          Icons.family_restroom_outlined,
          'Anak saya',
          () => visit(Family(s)),
        ),
      ),

    if (admin)
      Panel(
        padding: 0,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                'Catatan terbaru',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),

            const Divider(),

            if (recent.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  recorded == null
                      ? 'Data belum terkonfirmasi.'
                      : 'Belum ada catatan.',
                ),
              ),

            for (final e in recent)
              ListTile(
                title: Text(
                  e['name'] as String,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: Text('${e['group']} · ${status(e)}'),
                trailing: Text(hour(e['at'])),
              ),
          ],
        ),
      ),
  ];

  List<Widget> menu() => [
    Panel(
      padding: 0,
      child: Column(
        children: [
          if (admin) ...[
            tile(
              Icons.school_outlined,
              'Akademik',
              () => visit(AcademicPage(s)),
            ),

            const Divider(),

            tile(
              Icons.groups_outlined,
              'Data siswa',
              () => visit(Office(s, 'Siswa')),
            ),

            const Divider(),

            tile(
              Icons.people_outline,
              'Petugas dan wali',
              () => visit(Office(s, 'Akses')),
            ),

            const Divider(),

            tile(
              Icons.receipt_long_outlined,
              'Rekap absensi',
              () => visit(Report(s)),
            ),

            const Divider(),

            tile(Icons.schedule_outlined, 'Jam masuk', editSchedule),
          ],

          if (admin) const Divider(),

          if (admin || officer)
            tile(
              Icons.qr_code_scanner,
              'Pindai QR masuk',
              () => visit(Gate(s, schoolName)),
            ),

          if (guardian)
            tile(
              Icons.family_restroom_outlined,
              'Anak saya',
              () => visit(Family(s)),
            ),
        ],
      ),
    ),
  ];

  List<Widget> profile() => [
    Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(roleName, style: Theme.of(context).textTheme.titleLarge),

          const SizedBox(height: 8),

          Text(FirebaseAuth.instance.currentUser?.email ?? ''),

          const SizedBox(height: 8),

          Text(schoolName),

          const SizedBox(height: 8),

          const Text('ID sekolah'),

          SelectableText(s.root.id),
        ],
      ),
    ),

    Panel(
      padding: 0,
      child: Column(
        children: [
          tile(Icons.swap_horiz, 'Ganti sekolah', widget.changeSchool),

          const Divider(),

          tile(Icons.logout, 'Keluar', FirebaseAuth.instance.signOut),
        ],
      ),
    ),
  ];

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(['Absensi Siswa', 'Menu', 'Akun'][index]),
      actions: [
        IconButton(
          tooltip: 'Muat ulang',
          onPressed: busy ? null : () => run(load),
          icon: const Icon(Icons.refresh),
        ),
      ],
    ),

    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final widget in [
            ...feedback,
            ...(index == 0
                ? overview()
                : index == 1
                ? menu()
                : profile()),
          ])
            Padding(padding: const EdgeInsets.only(bottom: 12), child: widget),
        ],
      ),
    ),

    bottomNavigationBar: NavigationBar(
      selectedIndex: index,
      onDestinationSelected: (value) {
        if (!busy) {
          setState(() => index = value);
        }
      },
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          label: 'Beranda',
        ),

        NavigationDestination(
          icon: Icon(Icons.grid_view_outlined),
          label: 'Menu',
        ),

        NavigationDestination(icon: Icon(Icons.person_outline), label: 'Akun'),
      ],
    ),
  );
}
