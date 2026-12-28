import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:material_ui/material_ui.dart';

import 'activation.dart';
import 'dashboard.dart';
import 'store.dart';
import 'ui.dart';

final inbox = ValueNotifier<RowData?>(null);
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final appLinks = AppLinks();
  try {
    final firebase = await Firebase.initializeApp();
    final activationHost = emulator
        ? 'demo-absensi.invalid'
        : '${firebase.options.projectId}.web.app';
    appLinks.uriLinkStream.listen((link) {
      final key = activationKey(link, trustedHost: activationHost);
      if (key != null) pendingActivation.value = key;
    }, onError: (Object _) {});
    if (emulator) {
      await auth.useAuthEmulator('10.0.2.2', 9099, automaticHostMapping: false);
    }
    if (!emulator) {
      FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => inbox.value = message.data,
      );
      FirebaseMessaging.instance.getInitialMessage().then((message) {
        if (message != null) inbox.value = message.data;
      });
    }
    runApp(const AbsensiApp());
  } catch (_) {
    runApp(
      shell(
        'error',
        const PageBody('Absensi Siswa', [
          InlineNotice(
            'Aplikasi tidak dapat dimulai. Periksa konfigurasi Android.',
            tone: NoticeTone.error,
          ),
        ]),
      ),
    );
  }
}

Widget shell(String id, Widget home) => MaterialApp(
  key: ValueKey(id),
  title: 'Absensi Siswa',
  debugShowCheckedModeBanner: false,
  theme: appTheme(),
  locale: const Locale('id'),
  supportedLocales: const [Locale('id')],
  localizationsDelegates: GlobalMaterialLocalizations.delegates,
  home: home,
);

class AbsensiApp extends StatelessWidget {
  const AbsensiApp({super.key});
  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: auth.authStateChanges(),
    builder: (_, snap) {
      if (snap.connectionState == ConnectionState.waiting) {
        return shell(
          'load',
          const PageBody('Absensi Siswa', [LinearProgressIndicator()]),
        );
      }
      final user = snap.data;
      return user == null
          ? shell('start', const ActivationReceiver(child: Account()))
          : shell(user.uid, const ActivationReceiver(child: Lobby()));
    },
  );
}

final help = PageBody('Bantuan', [
  Panel(
    padding: 16,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading('Paket sekolah'),
        const SizedBox(height: 8),
        const Text(
          'Uji coba 7 hari sejak aktivasi. Paket Standar Rp25.000 per sekolah untuk 30 hari, termasuk kartu QR, absensi, laporan Excel dan notifikasi wali. Perpanjangan melalui verifikasi pembayaran manual.',
        ),
      ],
    ),
  ),
  Panel(
    padding: 16,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading('Akses akun'),
        const SizedBox(height: 8),
        const Text(
          'Buka tautan aktivasi dari email di perangkat ini dalam 15 menit. Kode undangan sekolah berbeda dan berlaku 48 jam. Gunakan alamat email yang diundang dan terima undangan setelah masuk. Hubungi admin sekolah jika akses belum muncul.',
        ),
      ],
    ),
  ),
  Panel(
    padding: 16,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading('Ketentuan dan privasi'),
        const SizedBox(height: 8),
        const Text(
          'Gunakan layanan hanya dengan kewenangan sekolah. Sekolah bertanggung jawab atas dasar pemrosesan data siswa. Identitas, relasi wali dan riwayat digunakan untuk absensi, pelaporan, pemberitahuan serta audit. Token perangkat digunakan untuk notifikasi. Kamera membaca kartu tanpa menyimpan rekaman.',
        ),
        const SizedBox(height: 12),
        const Text(
          'Jaga kerahasiaan kartu dan berkas unduhan. Laporkan kartu hilang kepada admin untuk dicabut. Jika jaringan terputus, periksa hasil di server sebelum mencatat ulang.',
        ),
        const SizedBox(height: 12),
        const Text(
          'Masa layanan berakhir tidak menghapus data secara otomatis. Retensi mengikuti persetujuan dengan sekolah. Sampaikan permintaan akses, koreksi atau penghapusan kepada admin sekolah untuk pemeriksaan dan tindak lanjut dengan pengelola layanan.',
        ),
      ],
    ),
  ),
]);

class Account extends StatefulWidget {
  const Account({super.key});
  @override
  State<Account> createState() => _Account();
}

class _Account extends State<Account> with Task<Account> {
  String email = '', password = '';
  @override
  Widget build(BuildContext context) => PageBody('Absensi Siswa', [
    heading('Masuk ke akun'),
    const Text('Catat kehadiran sekolah dan pantau waktu masuk serta pulang.'),
    Panel(
      child: AutofillGroup(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            field(
              'Email',
              (v) => email = v.trim(),
              type: TextInputType.emailAddress,
              autofillHints: const [AutofillHints.username, AutofillHints.email],
            ),
            const SizedBox(height: 16),
            field(
              'Kata sandi',
              (v) => password = v,
              secret: true,
              autofillHints: const [AutofillHints.password],
            ),
            for (final widget in feedback)
              Padding(padding: const EdgeInsets.only(top: 12), child: widget),
            const SizedBox(height: 20),
            primary('Masuk', () async {
              if (email.isEmpty || password.isEmpty) {
                throw const Failure('Isi email dan kata sandi.');
              }
              await auth.signInWithEmailAndPassword(
                email: email,
                password: password,
              );
            }, icon: Icons.login),
            TextButton(
              onPressed: busy
                  ? null
                  : () => visit(context, Registration('reset', email)),
              child: const Text('Reset kata sandi'),
            ),
          ],
        ),
      ),
    ),
    heading('Pendaftaran'),
    line(
      'Daftarkan sekolah',
      'Untuk administrator sekolah',
      icon: Icons.school_outlined,
      tap: busy ? null : () => visit(context, Registration('school', email)),
    ),
    line(
      'Daftar sebagai petugas atau wali',
      'Gunakan email undangan sekolah',
      icon: Icons.person_add_alt_outlined,
      tap: busy ? null : () => visit(context, Registration('register', email)),
    ),
    TextButton(
      onPressed: () => visit(context, help),
      child: const Text('Paket, bantuan dan privasi'),
    ),
  ], maxWidth: 460);
}

class Registration extends StatefulWidget {
  const Registration(this.purpose, this.email, {super.key});
  final String purpose, email;
  @override
  State<Registration> createState() => _Registration();
}

class _Registration extends State<Registration> with Task<Registration> {
  late String email = widget.email;
  String name = '', operatorName = '', start = '07:00';
  bool sent = false, agreed = false;
  bool get founder => widget.purpose == 'school';
  Future<void> request() async {
    if (!email.contains('@')) throw const Failure('Masukkan email yang valid.');
    if (founder && (!agreed || name.isEmpty || operatorName.isEmpty)) {
      throw const Failure('Lengkapi data dan setujui ketentuan.');
    }
    await api('request', {
      'purpose': widget.purpose,
      'email': email,
      if (founder) ...{
        'name': name,
        'operator': operatorName,
        'start': minutes(start),
        'agreed': agreed,
      },
    });
    sent = true;
  }

  @override
  Widget build(BuildContext context) => PageBody(
    sent
        ? 'Verifikasi email'
        : founder
        ? 'Daftar sekolah'
        : widget.purpose == 'reset'
        ? 'Pulihkan akun'
        : 'Daftar akun',
    [
      if (!sent) ...[
        Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (founder) ...[
                field('Nama sekolah', (v) => name = v.trim()),
                const SizedBox(height: 16),
                field('Nama administrator', (v) => operatorName = v.trim()),
                const SizedBox(height: 16),
                field(
                  'Jam masuk',
                  (v) => start = v.trim(),
                  initial: start,
                  hint: '07:00',
                ),
                const SizedBox(height: 16),
              ],
              field(
                'Email',
                (v) => email = v.trim(),
                initial: email,
                type: TextInputType.emailAddress,
              ),
              if (founder) ...[
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: agreed,
                  onChanged: (v) => setState(() => agreed = v!),
                  title: const Text(
                    'Saya mewakili sekolah dan menyetujui ketentuan layanan.',
                  ),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => visit(context, help),
                    child: const Text('Baca ketentuan layanan'),
                  ),
                ),
              ] else if (widget.purpose == 'register') ...[
                const SizedBox(height: 12),
                Text(
                  'Gunakan email yang diundang sekolah. Masukkan kode undangan setelah aktivasi.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
              for (final widget in feedback)
                Padding(padding: const EdgeInsets.only(top: 12), child: widget),
              const SizedBox(height: 20),
              primary('Kirim tautan email', request, icon: Icons.mail_outline),
            ],
          ),
        ),
      ] else ...[
        const InlineNotice(
          'Periksa kotak masuk email.',
          icon: Icons.mark_email_unread_outlined,
          live: true,
        ),
        Panel(
          padding: 16,
          child: Text(
            'Buka tautan untuk $email di perangkat yang memasang aplikasi ini. Tautan berlaku 15 menit. Jika akun sudah terdaftar, gunakan pemulihan akun.',
          ),
        ),
        ...feedback,
        action('Kirim ulang tautan', request),
      ],
    ],
    maxWidth: 460,
  );
}

Future<void> logout() async {
  inbox.value = null;
  if (!emulator) {
    try {
      final messaging = FirebaseMessaging.instance;
      final token = await messaging.getToken();
      if (token != null) await api('device', {'token': token, 'remove': true});
      await messaging.setAutoInitEnabled(false);
      await messaging.deleteToken();
    } catch (_) {
      /* A revoked session must still be able to sign out locally. */
    }
  }
  await auth.signOut();
}

class Lobby extends StatefulWidget {
  const Lobby({super.key});
  @override
  State<Lobby> createState() => _Lobby();
}

class _Lobby extends State<Lobby> with Task<Lobby>, WidgetsBindingObserver {
  Timer? accessTimer;
  bool checking = false;
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) checkAccess();
  }

  Future<void> checkAccess() async {
    final selected = school;
    if (selected == null ||
        checking ||
        busy ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    checking = true;
    try {
      final available = rows((await api('schools'))['schools']);
      if (!mounted || school != selected) return;
      final current = available
          .where((v) => v['id'] == selected.id)
          .firstOrNull;
      if (current == null ||
          current['role'] != selected.role ||
          selected.role == 'teacher' &&
              (selected.info['scan'] != current['scan'] ||
                  selected.info['correct'] != current['correct'] ||
                  selected.info['classes'].toString() !=
                      current['classes'].toString())) {
        Navigator.popUntil(context, (route) => route.isFirst);
        setState(() {
          schools = available;
          school = null;
          message = 'Hak akses berubah. Pilih kembali sekolah Anda.';
        });
      }
    } on Failure catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      checking = false;
    }
  }

  List<RowData> schools = [];
  School? school;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    accessTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => checkAccess(),
    );
    inbox.addListener(openNotification);
    run(() => load(auto: true));
  }

  @override
  void dispose() {
    accessTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    inbox.removeListener(openNotification);
    super.dispose();
  }

  Future<void> load({bool auto = false}) async {
    schools = rows((await api('schools'))['schools']);
    if (inbox.value != null) {
      await routeNotification();
    } else if (auto && schools.length == 1) {
      await choose(schools.first);
    }
  }

  Future<void> choose(RowData item) async {
    final next = School(item['id'], item);
    if (next.role != 'super') await next.refresh();
    school = next;
  }

  void openNotification() {
    if (inbox.value == null || !mounted) return;
    if (busy) {
      Future.delayed(const Duration(milliseconds: 300), openNotification);
      return;
    }
    Navigator.popUntil(context, (r) => r.isFirst);
    run(() => load());
  }

  Future<void> routeNotification() async {
    final data = inbox.value!;
    inbox.value = null;
    final item = schools
        .where((r) => r['id'] == data['school'] && r['role'] == 'guardian')
        .firstOrNull;
    if (item == null) {
      throw const Failure('Akses pemberitahuan tidak tersedia.');
    }
    await choose(item);
    final detail = await school!.call('open', {'event': data['event']});
    if (mounted) showChild(context, school!, detail);
  }

  @override
  Widget build(BuildContext context) {
    final s = school;
    if (auth.currentUser?.emailVerified != true) {
      return PageBody('Verifikasi akun', [
        const InlineNotice(
          'Gunakan Reset kata sandi untuk memverifikasi alamat email.',
          tone: NoticeTone.warning,
        ),
        action('Keluar', logout),
      ]);
    }
    if (s != null) {
      return Home(
        s,
        key: ValueKey(s.id),
        change: () {
          setState(() => school = null);
          run(() => load());
        },
      );
    }
    return PageBody('Pilih sekolah', [
      Text(auth.currentUser?.email ?? ''),
      ...feedback,
      for (final item in schools)
        line(
          item['name'],
          roles[item['role']]!,
          icon: Icons.school_outlined,
          tap: () => run(() => choose(item)),
        ),
      if (!busy && schools.isEmpty)
        const InlineNotice(
          'Belum ada sekolah yang dapat dibuka. Terima undangan dari admin atau periksa kembali akses Anda.',
          icon: Icons.school_outlined,
        ),
      primary('Terima undangan', () async {
        final v = await ask(context, 'Undangan sekolah', ['Kode undangan']);
        if (v == null) return;
        await api('accept', {'code': v.first});
        await load(auto: true);
      }),
      action('Muat ulang', () => load()),
      if (schools.isEmpty)
        action('Daftarkan sekolah', () async {
          final v = await ask(
            context,
            'Daftar dan setujui ketentuan',
            ['Nama sekolah', 'Administrator', 'Jam masuk'],
            initial: ['', '', '07:00'],
          );
          if (v == null) return;
          await api('found', {
            'name': v[0],
            'operator': v[1],
            'start': minutes(v[2]),
            'agreed': true,
          });
          await load(auto: true);
        }),
      action('Bantuan dan ketentuan', () => visit(context, help)),
      action('Keluar', logout),
    ]);
  }
}
