import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';

import 'academic.dart';
import 'attendance.dart';
import 'main.dart' show help, logout;
import 'office.dart';
import 'store.dart';
import 'ui.dart';

Future<void> showChild(BuildContext context, School s, RowData detail) =>
    visit(context, Report(s, nis: detail['nis'], day: detail['day']));
const tabs = {
  'Beranda': Icons.home_outlined,
  'Siswa': Icons.groups_outlined,
  'Absensi': Icons.fact_check_outlined,
  'Laporan': Icons.description_outlined,
  'Pindai': Icons.qr_code_scanner,
  'Riwayat': Icons.history,
  'Notifikasi': Icons.notifications_outlined,
  'Ringkasan': Icons.dashboard_outlined,
  'Sekolah': Icons.school_outlined,
  'Pembayaran': Icons.payments_outlined,
  'Akun': Icons.person_outline,
};
List<String> destinations(String role) => [
  ...switch (role) {
    'super' => ['Ringkasan', 'Sekolah', 'Pembayaran'],
    'guardian' => ['Beranda', 'Riwayat', 'Notifikasi'],
    'gate' => ['Beranda', 'Pindai', 'Riwayat'],
    'principal' => ['Beranda', 'Absensi', 'Laporan'],
    _ => ['Beranda', 'Siswa', 'Absensi', 'Laporan'],
  },
  'Akun',
];

class Home extends StatefulWidget {
  const Home(
    this.s, {
    required this.change,
    this.pushEnabled = true,
    super.key,
  });
  final School s;
  final VoidCallback change;
  final bool pushEnabled;
  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> with Task<Home> {
  School get s => widget.s;
  int index = 0;
  StreamSubscription? refresh, push;
  Future<void> enable() async {
    if (emulator) {
      throw const Failure(
        'Notifikasi perangkat tidak aktif pada emulator lokal.',
      );
    }
    final fcm = FirebaseMessaging.instance;
    await fcm.setAutoInitEnabled(true);
    final status = await fcm.requestPermission();
    if (status.authorizationStatus != AuthorizationStatus.authorized) {
      throw const Failure('Aktifkan izin notifikasi dari pengaturan Android.');
    }
    final token = await fcm.getToken();
    if (token == null) {
      throw const Failure('Perangkat belum terdaftar. Coba lagi.');
    }
    await api('device', {'token': token});
    message = 'Notifikasi aktif pada perangkat ini.';
  }

  @override
  void initState() {
    super.initState();
    if (s.guardian && !emulator && widget.pushEnabled) {
      run(enable);
      refresh = FirebaseMessaging.instance.onTokenRefresh.listen((token) async {
        try {
          await api('device', {'token': token});
        } catch (_) {
          if (mounted) {
            setState(() => message = 'Daftarkan ulang notifikasi dari Akun.');
          }
        }
      });
      push = FirebaseMessaging.onMessage.listen((event) {
        if (!mounted || event.data['school'] != s.id) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Ada pembaruan kehadiran.'),
            action: SnackBarAction(
              label: 'Lihat',
              onPressed: () => setState(() => index = 2),
            ),
          ),
        );
      });
    }
  }

  @override
  void dispose() {
    push?.cancel();
    refresh?.cancel();
    super.dispose();
  }

  Widget account() => PageBody('Akun', [
    heading(s.info['name']),
    Text('${roles[s.role]} · ${auth.currentUser?.email ?? ""}'),
    ...feedback,
    if (s.admin) ...[
      line(
        'Akademik',
        'Profil sekolah, jadwal, kelas dan kalender',
        icon: Icons.calendar_month_outlined,
        tap: () => visit(context, AcademicPage(s)),
      ),
      line(
        'Pengguna dan wali',
        'Undangan dan hak akses',
        icon: Icons.group_add_outlined,
        tap: () => visit(context, Members(s)),
      ),
      line(
        'Langganan',
        '${s.info["plan"]} · ${s.info["remaining"]} hari tersisa',
        icon: Icons.receipt_long_outlined,
        tap: () => visit(context, Management(s, 'payments')),
      ),
    ],
    if (s.admin || s.role == 'super')
      line(
        'Audit',
        'Riwayat perubahan',
        icon: Icons.manage_search,
        tap: () =>
            visit(context, Management(s, s.admin ? 'audit' : 'platformAudit')),
      ),
    if (s.guardian) action('Aktifkan notifikasi', enable),
    if (s.role != 'super')
      action('Ganti sekolah atau terima undangan', () async {
        widget.change();
      }),
    action('Bantuan dan privasi', () => visit(context, help)),
    action('Keluar', logout),
  ]);
  @override
  Widget build(BuildContext context) {
    final items = destinations(s.role);
    final label = items[index];
    final body = switch (label) {
      'Beranda' => Report(s, dashboard: true),
      'Siswa' => Students(s),
      'Pindai' => Gate(s),
      'Akun' => account(),
      'Notifikasi' => Management(s, 'notifications'),
      'Ringkasan' => Management(s, 'platform', overview: true),
      'Sekolah' => Management(s, 'platform'),
      'Pembayaran' => Management(s, 'pending'),
      _ => Report(s, period: label == 'Laporan'),
    };
    final small =
        MediaQuery.sizeOf(context).width / items.length < 76 ||
        MediaQuery.textScalerOf(context).scale(12) > 15;
    return Scaffold(
      body: KeyedSubtree(key: ValueKey(label), child: body),
      bottomNavigationBar: NavigationBar(
        labelBehavior: small
            ? NavigationDestinationLabelBehavior.onlyShowSelected
            : NavigationDestinationLabelBehavior.alwaysShow,
        height: 72,
        backgroundColor: Colors.white,
        indicatorColor: const Color(0xffccebe7),
        selectedIndex: index,
        onDestinationSelected: (i) async {
          if (items[i] == 'Pindai') {
            await visit(context, Gate(s));
            return;
          }
          setState(() => index = i);
        },
        destinations: [
          for (final name in items)
            NavigationDestination(
              icon: Icon(tabs[name]),
              label: name,
              tooltip: name,
            ),
        ],
      ),
    );
  }
}

class Management extends StatefulWidget {
  const Management(this.s, this.op, {super.key, this.overview = false});
  final School s;
  final String op;
  final bool overview;
  @override
  State<Management> createState() => _Management();
}

class _Management extends State<Management> with Task<Management> {
  School get s => widget.s;
  String get op => widget.op;
  List<RowData> items = [];
  String query = '', status = '', instructions = '';
  @override
  void initState() {
    super.initState();
    run(load);
  }

  Future<void> load() async {
    items = [];
    if (op == 'payments') await s.refresh();
    final response = await s.call(op);
    instructions = response['instructions'] ?? '';
    items = rows(response['items']);
  }

  Future<void> decide(RowData p, bool approve) async {
    final v = await ask(
      context,
      approve ? 'Verifikasi pembayaran?' : 'Tolak pembayaran?',
      ['Alasan dan referensi'],
    );
    if (v == null) return;
    await s.call('decide', {
      'school': p['school'],
      'payment': p['id'],
      'approve': approve,
      'reason': v.first,
    });
    await load();
    message = 'Pengajuan diproses.';
  }

  Future<void> open(RowData item) async {
    final data = await s.call('open', {'event': item['id']});
    if (mounted) await showChild(context, s, data);
    await load();
  }

  @override
  Widget build(BuildContext context) {
    const plans = ['Aktif', 'Uji coba', 'Berakhir', 'Ditangguhkan'];
    final title = widget.overview
        ? 'Ringkasan'
        : const {
            'payments': 'Langganan',
            'notifications': 'Notifikasi',
            'platform': 'Sekolah',
            'pending': 'Pembayaran',
            'audit': 'Audit sekolah',
            'platformAudit': 'Audit platform',
          }[op]!;
    final data = items
        .where(
          (e) =>
              jsonEncode(e).toLowerCase().contains(query) &&
              (status == '' || e['plan'] == status),
        )
        .toList();
    return PageBody(
      title,
      [
        ...feedback,
        if (op == 'payments') ...[
          heading('${s.info["plan"]} · ${s.info["remaining"]} hari tersisa'),
          Text('Akhir layanan ${stamp(s.info["until"])} waktu perangkat'),
          const Text(
            'Standar · Rp25.000 per sekolah untuk 30 hari. Perpanjangan dihitung dari akhir masa aktif atau waktu persetujuan jika sudah berakhir.',
          ),
          Text(instructions),
          primary('Ajukan pembayaran', () async {
            final values = await ask(context, 'Konfirmasi transfer', [
              'Referensi pembayaran',
            ]);
            if (values == null) return;
            await s.call('buy', {'reference': values.first});
            await load();
          }),
          heading('Riwayat pembayaran'),
          for (final p in items)
            line(
              '${p["status"]} · Rp${p["amount"]}',
              '${stamp(p["at"])} · ${p["reference"]}\n${p["reason"] ?? ""}',
            ),
        ] else if (op == 'notifications') ...[
          for (final n in items)
            line(
              '${n["mode"] == "arrival" ? "Masuk" : "Pulang"}${n['late'] ? ' terlambat' : ''} · ${n["nis"]}',
              '${dateLabel(n["day"])} · ${n["read"] ? "Dibaca" : "Belum dibaca"}',
              icon: n['read'] ? Icons.drafts_outlined : Icons.mail_outline,
              tap: () => run(() => open(n)),
            ),
        ] else if (op == 'platform' && widget.overview) ...[
          heading('${items.length} sekolah terdaftar'),
          for (final plan in plans)
            line(
              plan,
              '${items.where((e) => e['plan'] == plan).length} sekolah',
            ),
          action(
            'Audit platform',
            () => visit(context, Management(s, 'platformAudit')),
          ),
        ] else if (op == 'platform') ...[
          field('Cari sekolah', (v) => setState(() => query = v.toLowerCase())),
          select(
            'Layanan',
            {'': 'Semua', for (final p in plans) p: p},
            status,
            (v) => setState(() => status = v),
          ),
          for (final item in data)
            ExpansionTile(
              title: Text(item['name']),
              subtitle: Text('${item["plan"]} · ${item["remaining"]} hari'),
              children: [
                SelectableText(
                  'ID ${item["id"]}\nAkhir layanan ${stamp(item["until"])}',
                ),
                action(item['enabled'] ? 'Tangguhkan' : 'Aktifkan', () async {
                  final v = await ask(context, 'Ubah akses sekolah', [
                    'Alasan',
                  ]);
                  if (v != null) {
                    await s.call('toggle', {
                      'school': item['id'],
                      'enabled': !item['enabled'],
                      'reason': v.first,
                    });
                    await load();
                  }
                }),
              ],
            ),
        ] else if (op == 'pending') ...[
          for (final p in items)
            ExpansionTile(
              title: Text(p['name']),
              subtitle: Text('Rp${p["amount"]} · ${stamp(p["at"])}'),
              children: [
                SelectableText(
                  'Referensi ${p["reference"]}\nID sekolah ${p["school"]}',
                ),
                primary('Verifikasi', () => decide(p, true)),
                action('Tolak', () => decide(p, false)),
              ],
            ),
        ] else ...[
          field(
            'Cari 200 perubahan terbaru',
            (v) => setState(() => query = v.toLowerCase()),
          ),
          for (final a in data)
            ExpansionTile(
              title: Text(a['action']),
              subtitle: Text('${stamp(a["at"])} · ${a["target"]}'),
              children: [
                SelectableText(
                  'Pelaku ${a["actor"]}\n${a["reason"]}\nSebelum\n${const JsonEncoder.withIndent("  ").convert(a["before"])}\nSesudah\n${const JsonEncoder.withIndent("  ").convert(a["after"])}',
                ),
              ],
            ),
        ],
        if (!busy && data.isEmpty) const Text('Belum ada data.'),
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
