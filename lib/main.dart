import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'firebase_options.dart';
import 'store.dart';
import 'ui.dart';
import 'office.dart';
import 'attendance.dart';

final auth = FirebaseAuth.instance;
final prefs = SharedPreferencesAsync();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: false,
  );
  runApp(const AbsensiApp());
}

Widget shell(String id, Widget page) => MaterialApp(
  key: ValueKey(id),
  title: 'Absensi Siswa',
  theme: ThemeData(colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal)),
  home: page,
);

class AbsensiApp extends StatelessWidget {
  const AbsensiApp({super.key});

  @override
  Widget build(BuildContext context) => StreamBuilder<User?>(
    stream: auth.userChanges(),
    builder: (_, snap) {
      if (snap.hasError) {
        return shell('error', PageBody('Akun', [Text('${snap.error}')]));
      }
      if (snap.connectionState == ConnectionState.waiting) {
        return shell(
          'load',
          const PageBody('Memuat akun', [LinearProgressIndicator()]),
        );
      }

      final user = snap.data;
      if (user == null) return shell('auth', const Account());
      if (!user.emailVerified) return shell(user.uid, const Verify());
      return Lobby(key: ValueKey(user.uid), user: user);
    },
  );
}

class Account extends StatefulWidget {
  const Account({super.key});

  @override
  State<Account> createState() => _Account();
}

class _Account extends State<Account> with Task<Account> {
  String email = '';
  String password = '';

  Future<void> register(bool founder) async {
    List<String>? info;
    if (founder) {
      info = await ask(
        context,
        'Sekolah baru',
        ['Nama sekolah', 'Nama admin', 'Jam masuk'],
        initial: ['', '', '07:00'],
      );
      if (info == null) return;
      label(info[0]);
      label(info[1]);
      minutes(info[2]);
    }

    final c = await auth.createUserWithEmailAndPassword(
      email: email.trim(),
      password: password,
    );
    if (info != null) {
      await prefs.setString('draft:${c.user!.uid}', jsonEncode(info));
    }
    await c.user!.sendEmailVerification();
  }

  @override
  Widget build(BuildContext context) => PageBody('Absensi Siswa', [
    TextField(
      decoration: const InputDecoration(labelText: 'Email'),
      keyboardType: TextInputType.emailAddress,
      onChanged: (v) => email = v,
    ),
    TextField(
      decoration: const InputDecoration(labelText: 'Kata sandi'),
      obscureText: true,
      onChanged: (v) => password = v,
    ),
    ...feedback,
    action('Masuk', () async {
      await auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password,
      );
    }),
    action('Daftarkan sekolah', () => register(true)),
    action('Daftar sebagai petugas atau wali', () => register(false)),
    action('Reset kata sandi', () async {
      await auth.sendPasswordResetEmail(email: email.trim());
      message = 'Periksa email untuk melanjutkan pemulihan akun.';
    }),
  ]);
}

class Verify extends StatefulWidget {
  const Verify({super.key});

  @override
  State<Verify> createState() => _Verify();
}

class _Verify extends State<Verify> with Task<Verify> {
  @override
  Widget build(BuildContext context) => PageBody('Verifikasi email', [
    Text('Buka tautan verifikasi di ${auth.currentUser?.email}.'),
    ...feedback,
    action('Saya sudah memverifikasi email', () async {
      await auth.currentUser!.reload();
      await auth.currentUser!.getIdToken(true);
      message = 'Periksa kembali status verifikasi email.';
    }),
    action(
      'Kirim ulang email',
      () => auth.currentUser!.sendEmailVerification(),
    ),
    action('Keluar', auth.signOut),
  ]);
}

class Lobby extends StatefulWidget {
  const Lobby({super.key, required this.user});

  final User user;

  @override
  State<Lobby> createState() => _Lobby();
}

class _Lobby extends State<Lobby> {
  School? school;
  Stream<DocumentSnapshot<RowData>>? membership;
  bool loading = true;
  String error = '';

  String get keyName => 'school:${widget.user.uid}';
  String get draft => 'draft:${widget.user.uid}';

  @override
  void initState() {
    super.initState();
    restore();
  }

  Future<void> restore() async {
    try {
      await widget.user.getIdToken(true);
      final saved = await prefs.getString(keyName);
      if (saved != null) {
        await select(saved);
      } else {
        final raw = await prefs.getString(draft);
        if (raw != null) {
          await found(List<String>.from(jsonDecode(raw) as List));
        }
      }
    } catch (e) {
      error = e.toString();
    }
    if (mounted) setState(() => loading = false);
  }

  Future<void> found(List<String> data) async {
    final s = School(widget.user.uid);
    await s.create(data[0], data[1], minutes(data[2]));
    await select(s.root.id);
    await prefs.remove(draft);
  }

  Future<void> select(String? id) async {
    if (id == null) {
      await prefs.remove(keyName);
    } else {
      docId(id);
      await prefs.setString(keyName, id);
    }

    if (!mounted) return;
    setState(() {
      school = id == null ? null : School(id);
      membership = school?.members
          .doc(widget.user.uid)
          .snapshots(includeMetadataChanges: true);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      return shell(
        'load',
        const PageBody('Memuat sekolah', [LinearProgressIndicator()]),
      );
    }

    Widget setup(String note) => shell(
      'setup:${school?.root.id}',
      Setup(note: note, select: select, found: found, uid: widget.user.uid),
    );

    final s = school;
    if (s == null) return setup(error.isEmpty ? 'Menunggu aktivasi.' : error);

    return StreamBuilder<DocumentSnapshot<RowData>>(
      key: ValueKey(s.root.id),
      stream: membership,
      builder: (_, snap) {
        final doc = snap.data;
        if (snap.hasError ||
            doc == null ||
            doc.metadata.isFromCache ||
            doc.metadata.hasPendingWrites) {
          return setup(
            snap.hasError
                ? 'Gagal memeriksa akses. ${snap.error}'
                : 'Menunggu konfirmasi akses dari server.',
          );
        }

        final data = doc.data();
        if (data == null || data['active'] != true) {
          return setup('Menunggu aktivasi di sekolah ${s.root.id}.');
        }

        final role = data['role'] as String;
        return shell('${widget.user.uid}/${s.root.id}/$role', Home(s, role));
      },
    );
  }
}

class Setup extends StatefulWidget {
  const Setup({
    super.key,
    required this.note,
    required this.select,
    required this.found,
    required this.uid,
  });

  final String note;
  final String uid;
  final Future<void> Function(String?) select;
  final Future<void> Function(List<String>) found;

  @override
  State<Setup> createState() => _Setup();
}

class _Setup extends State<Setup> with Task<Setup> {
  @override
  Widget build(BuildContext context) => PageBody('Aktivasi sekolah', [
    SelectableText('UID akun Anda\n${widget.uid}'),
    const Text(
      'Tunjukkan UID kepada operator sekolah untuk penugasan atau tautan anak.',
    ),
    Text(widget.note),
    ...feedback,
    action('Masukkan ID sekolah', () async {
      final v = await ask(context, 'Sekolah tujuan', ['ID sekolah']);
      if (v != null) await widget.select(v.first);
    }),
    action('Saya pendiri sekolah', () async {
      final v = await ask(
        context,
        'Lanjutkan pendaftaran',
        ['Nama sekolah', 'Nama admin', 'Jam masuk'],
        initial: ['', '', '07:00'],
      );
      if (v != null) await widget.found(v);
    }),
    action('Keluar', auth.signOut),
  ]);
}

class Home extends StatefulWidget {
  const Home(this.s, this.role, {super.key});

  final School s;
  final String role;

  @override
  State<Home> createState() => _Home();
}

class _Home extends State<Home> with Task<Home> {
  String title = 'Sekolah';
  String instruction = '';

  School get s => widget.s;

  @override
  void initState() {
    super.initState();
    run(load);
  }

  Future<void> load() async {
    final data = (await s.root.get(server)).data()!;
    title = data['name'];
    if (widget.role != 'admin') return;

    final active = s.students.where('active', isEqualTo: true);
    if ((await active.limit(1).get(server)).docs.isEmpty) {
      instruction = 'Impor daftar siswa.';
    } else if ((await active.where('token', isNull: true).limit(1).get(server))
        .docs
        .isNotEmpty) {
      instruction = 'Siapkan kartu siswa.';
    } else {
      final d = (await s.day(await s.today()).get(server)).data();
      instruction = d?['open'] == true
          ? 'Sesi gerbang terbuka.'
          : 'Buka sesi hari ini.';
    }
  }

  Future<void> visit(Widget page) async {
    await Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));
    if (mounted) await load();
  }

  @override
  Widget build(BuildContext context) => PageBody(title, [
    SelectableText('ID sekolah\n${s.root.id}'),
    Text(instruction),
    ...feedback,
    if (widget.role == 'admin') ...[
      action('Data siswa, impor, dan kartu', () => visit(Office(s, 'Siswa'))),
      action('Akses petugas dan wali', () => visit(Office(s, 'Akses'))),
      action('Ubah jam masuk', () async {
        final data = (await s.root.get(server)).data()!;
        if (!context.mounted) return;
        final v = await ask(
          context,
          'Jadwal untuk sesi baru',
          ['Jam masuk'],
          initial: [minuteLabel(data['minutes'])],
        );
        if (v != null) await s.root.update({'minutes': minutes(v.first)});
      }),
      action('Buka sesi hari ini', () async {
        await s.session(true);
        await load();
      }),
      action('Tutup sesi hari ini', () async {
        await s.session(false);
        await load();
      }),
      action('Rekap dan ekspor', () => visit(Report(s))),
    ],
    if (widget.role == 'guardian') action('Anak saya', () => visit(Family(s))),
    if (widget.role != 'guardian')
      action('Scan masuk', () => visit(Gate(s, title))),
    action('Keluar', auth.signOut),
  ]);
}
