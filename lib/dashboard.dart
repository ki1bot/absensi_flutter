import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';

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
  final scaffoldKey = GlobalKey<ScaffoldState>();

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

    if (!admin && !officer) return;

    final day = await s.today();
    final session = (await s.day(day).get(server)).data();

    if (!admin) {
      if (mounted) {
        setState(() {
          date = day;
          sessionOpen = session?['open'] == true;
        });
      }

      return;
    }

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
      date = day;
      sessionOpen = session?['open'] == true;
      totalStudents = pupils.length;
      recorded = entries.length;

      late = entries.where((e) => !timely(e['at'], e['cut'])).length;

      pending = pupils.where((p) => !ids.contains(p.id)).length;

      recent = entries.take(5).toList();
    });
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

    final value = await ask(
      context,
      'Jam masuk untuk sesi baru',
      ['Jam masuk (HH:MM)'],
      initial: [minuteLabel(data['minutes'] as int)],
    );

    if (value == null) return;

    await s.root.update({'minutes': minutes(value.first)});

    if (!mounted) return;

    message = 'Jam masuk untuk sesi baru disimpan.';

    await load();
  }

  Future<void> closeSession() async {
    final value = await ask(context, 'Tutup sesi absensi hari ini?', []);

    if (value == null) return;

    await s.session(false);
    await load();
  }

  void openMenu(Future<void> Function() work) {
    if (scaffoldKey.currentState?.isDrawerOpen == true) {
      scaffoldKey.currentState!.closeDrawer();
    }

    run(work);
  }

  Widget menu(IconData icon, String label, Future<void> Function() work) =>
      ListTile(
        minLeadingWidth: 24,
        leading: Icon(icon, size: 21),
        title: Text(label),
        enabled: !busy,
        onTap: busy ? null : () => openMenu(work),
      );

  Widget navigation() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const SizedBox(height: 12),

      ListTile(
        leading: const Icon(Icons.dashboard_outlined, size: 21),
        title: const Text('Ringkasan'),
        selected: true,
        selectedTileColor: const Color(0xffe8f0eb),
        selectedColor: brandColor,
        onTap: busy ? null : () => openMenu(load),
      ),

      if (admin) ...[
        menu(
          Icons.groups_outlined,
          'Data siswa',
          () => visit(Office(s, 'Siswa')),
        ),

        menu(
          Icons.manage_accounts_outlined,
          'Petugas dan wali',
          () => visit(Office(s, 'Akses')),
        ),

        menu(
          Icons.receipt_long_outlined,
          'Rekap absensi',
          () => visit(Report(s)),
        ),

        menu(Icons.schedule_outlined, 'Jam masuk', editSchedule),
      ],

      if (admin || officer)
        menu(
          Icons.qr_code_scanner,
          'Pindai QR masuk',
          () => visit(Gate(s, schoolName)),
        ),

      if (guardian)
        menu(
          Icons.family_restroom_outlined,
          'Anak saya',
          () => visit(Family(s)),
        ),

      const SizedBox(height: 16),
      const Divider(),

      menu(Icons.swap_horiz, 'Ganti sekolah', widget.changeSchool),

      menu(Icons.logout, 'Keluar', FirebaseAuth.instance.signOut),
    ],
  );

  Widget metric(String title, int? value) => Expanded(
    child: Padding(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: Theme.of(context).textTheme.bodySmall),

          const SizedBox(height: 8),

          Text(
            value == null ? '—' : '$value',
            style: Theme.of(context).textTheme.headlineSmall
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ],
      ),
    ),
  );

  Widget metrics(bool wide) => Panel(
    padding: 0,
    child: Column(
      children: [
        Row(
          children: [
            metric('Siswa aktif', totalStudents),
            metric('Masuk tercatat', recorded),

            if (wide) ...[
              metric('Terlambat', late),

              metric('Siswa aktif belum tercatat', pending),
            ],
          ],
        ),

        if (!wide) ...[
          const Divider(),

          Row(
            children: [
              metric('Terlambat', late),

              metric('Siswa aktif belum tercatat', pending),
            ],
          ),
        ],
      ],
    ),
  );

  Widget sessionPanel() => Panel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Sesi absensi masuk',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),

            Icon(
              sessionOpen == true
                  ? Icons.check_circle_outline
                  : Icons.info_outline,
              color: sessionOpen == true ? brandColor : Colors.grey,
            ),
          ],
        ),

        const SizedBox(height: 8),

        Text(
          sessionOpen == null
              ? 'Belum terkonfirmasi dari server'
              : sessionOpen!
              ? 'Sesi terbuka'
              : 'Sesi tidak terbuka',
        ),

        const SizedBox(height: 16),

        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            if (admin && sessionOpen != null)
              OutlinedButton(
                onPressed: busy
                    ? null
                    : () => run(
                        sessionOpen!
                            ? closeSession
                            : () async {
                                await s.session(true);
                                await load();
                              },
                      ),
                child: Text(sessionOpen! ? 'Tutup sesi' : 'Buka sesi'),
              ),

            FilledButton.icon(
              onPressed: busy || sessionOpen != true
                  ? null
                  : () => run(() => visit(Gate(s, schoolName))),
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Pindai QR masuk'),
            ),
          ],
        ),
      ],
    ),
  );

  Widget activity() => Panel(
    padding: 0,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Aktivitas masuk terbaru',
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
                  : 'Belum ada absensi masuk yang tercatat.',
            ),
          ),

        for (final e in recent)
          ListTile(
            title: Text(e['name'] as String),
            subtitle: Text('${e['group']} · ${status(e)}'),
            trailing: Text('${hour(e['at'])} WIB'),
          ),
      ],
    ),
  );

  Widget content(double width) => ListView(
    padding: EdgeInsets.all(width >= 720 ? 28 : 16),
    children: [
      Text(
        schoolName,
        style: Theme.of(context).textTheme.headlineMedium
            ?.copyWith(fontWeight: FontWeight.w700),
      ),

      const SizedBox(height: 4),

      Text(date == null ? roleName : '$roleName · ${dateLabel(date!)} WIB'),

      const SizedBox(height: 16),

      ...feedback,

      if (admin) ...[metrics(width >= 620), const SizedBox(height: 16)],

      if (admin || officer) sessionPanel(),

      if (admin) ...[const SizedBox(height: 16), activity()],

      if (guardian)
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Kehadiran anak',
                style: Theme.of(context).textTheme.titleMedium,
              ),

              const SizedBox(height: 8),

              const Text(
                'Lihat catatan masuk anak yang '
                'terhubung dengan akun Anda.',
              ),

              const SizedBox(height: 16),

              FilledButton(
                onPressed: busy ? null : () => run(() => visit(Family(s))),
                child: const Text('Anak saya'),
              ),
            ],
          ),
        ),

      const SizedBox(height: 16),

      ExpansionTile(
        title: const Text('Identitas sekolah'),
        children: [SelectableText(s.root.id)],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final desktop = constraints.maxWidth >= 940;

      return Scaffold(
        key: scaffoldKey,

        appBar: AppBar(
          title: const Text('Absensi Siswa'),
          actions: [
            IconButton(
              tooltip: 'Muat ulang',
              onPressed: busy ? null : () => run(load),
              icon: const Icon(Icons.refresh),
            ),

            const SizedBox(width: 8),
          ],
        ),

        drawer: desktop
            ? null
            : Drawer(
                child: SafeArea(child: ListView(children: [navigation()])),
              ),

        body: SafeArea(
          child: Row(
            children: [
              if (desktop)
                Container(
                  width: 244,
                  color: Colors.white,
                  child: ListView(children: [navigation()]),
                ),

              if (desktop) const VerticalDivider(width: 1, color: borderColor),

              Expanded(
                child: LayoutBuilder(
                  builder: (_, inner) => content(inner.maxWidth),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}
