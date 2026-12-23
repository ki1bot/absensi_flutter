import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'documents.dart';
import 'office.dart';
import 'store.dart';
import 'ui.dart';

Future<DateTime?> chooseDay(
  BuildContext context,
  DateTime initial,
  DateTime today,
) => showDatePicker(
  context: context,
  initialDate: DateTime(initial.year, initial.month, initial.day),
  firstDate: DateTime(1970),
  lastDate: DateTime(today.year, today.month, today.day),
);

class Gate extends StatefulWidget {
  const Gate(this.s, this.schoolName, {super.key});

  final School s;
  final String schoolName;

  @override
  State<Gate> createState() => _Gate();
}

class _Gate extends State<Gate> with Task<Gate> {
  DateTime? date;
  final elapsed = Stopwatch();
  Ref? pending;
  String? token;
  String result = '';
  bool scanning = false;

  @override
  void initState() {
    super.initState();
    run(prepare);
  }

  Future<void> prepare() async {
    scanning = false;
    result = '';
    final current = await widget.s.today();
    date = current;
    elapsed.reset();
    elapsed.start();

    final d = (await widget.s.day(current).get(server)).data();
    if (d?['open'] != true) {
      throw StateError('Sesi tidak tersedia. Hubungi operator.');
    }
    scanning = true;
  }

  Future<void> showEntry(Ref r, String title) async {
    final e = (await r.get(server)).data();
    if (e == null) throw StateError('Catatan belum ditemukan di server.');

    result =
        '$title\n${e['name']} · NIS ${e['nis']} · Kelas ${e['group']}\n'
        '${hour(e['at'])} WIB · ${status(e)}';
    pending = null;
    token = null;
  }

  Future<void> read(String value) async {
    if (!scanning || busy) return;

    await run(() async {
      scanning = false;
      token = value;

      try {
        final now = date!.add(elapsed.elapsed);
        if (dayKey(now) != dayKey(date!)) {
          throw StateError('Tanggal berganti. Buka sesi hari ini.');
        }

        final scan = await widget.s.scan(value, now, (r) => pending = r);
        await showEntry(
          scan.entry,
          scan.first ? 'Masuk tercatat' : 'Sudah tercatat',
        );
      } on StateError catch (e) {
        token = null;
        pending = null;
        result = e.message;
      } catch (_) {
        result =
            'Belum terkonfirmasi. Periksa kembali setelah jaringan tersambung.';
      }
    });
  }

  Future<void> recover() async {
    final ref = pending;
    if (ref != null) {
      final d = await ref.get(server);
      if (d.exists) {
        await showEntry(ref, 'Tercatat di server');
        return;
      }
    } else if (token != null && RegExp(r'^[a-f0-9]{48}$').hasMatch(token!)) {
      final c = (await widget.s.cards.doc(token!).get(server)).data();
      if (c != null) {
        final r = widget.s
            .day(date!)
            .collection('entries')
            .doc(c['nis'] as String);
        if ((await r.get(server)).exists) {
          await showEntry(r, 'Tercatat di server');
          return;
        }
      }
    }

    pending = null;
    token = null;
    result = 'Belum ada catatan yang terkonfirmasi. Periksa sesi, lalu pindai kembali.';
  }

  @override
  Widget build(BuildContext context) => PageBody('Scan masuk', [
    Text(
      '${widget.schoolName} · ${date == null ? 'Memeriksa sesi' : dateLabel(date!)} WIB',
    ),
    ...feedback,
    if (scanning && !busy)
      SizedBox(
        height: 330,
        child: MobileScanner(
          onDetect: (capture) {
            final value = capture.barcodes.firstOrNull?.rawValue;
            if (value != null) read(value);
          },
          errorBuilder: (_, error) => Center(
            child: Text(
              'Kamera belum tersedia. Di Pengaturan Android, buka Aplikasi → '
              'Absensi Siswa → Izin → Kamera, lalu coba lagi.\n${error.errorCode.name}',
            ),
          ),
        ),
      ),
    if (result.isNotEmpty)
      Text(result, style: Theme.of(context).textTheme.titleMedium),
    if (token != null)
      action('Periksa catatan dari server', recover)
    else
      action(scanning ? 'Coba lagi kamera' : 'Siapkan pemindai', prepare),
  ]);
}

class Family extends StatefulWidget {
  const Family(this.s, {super.key});

  final School s;

  @override
  State<Family> createState() => _Family();
}

class _Family extends State<Family> with WidgetsBindingObserver {
  DateTime? today;
  DateTime? selected;
  String? child;
  String failure = '';
  Timer? midnight;
  int generation = 0;
  bool follow = true;

  late final links = widget.s
      .children(widget.s.uid)
      .orderBy(FieldPath.documentId)
      .snapshots(includeMetadataChanges: true);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
  }

  @override
  void dispose() {
    generation++;
    midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      refresh();
    } else {
      generation++;
      midnight?.cancel();
      setState(() => today = null);
    }
  }

  Future<void> refresh() async {
    final id = ++generation;
    try {
      final d = await widget.s.today();
      if (!mounted || id != generation) return;

      setState(() {
        today = d;
        if (follow || selected == null) selected = d;
        failure = '';
      });

      midnight?.cancel();
      midnight = Timer(
        DateTime.utc(d.year, d.month, d.day + 1).difference(d),
        refresh,
      );
    } catch (_) {
      if (mounted && id == generation) {
        setState(() {
          today = null;
          failure = 'Koneksi terputus.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (today == null) {
      return PageBody('Anak saya', [
        Text(failure.isEmpty ? 'Menunggu waktu server.' : failure),
        TextButton(onPressed: refresh, child: const Text('Muat ulang')),
      ]);
    }

    return StreamBuilder<QuerySnapshot<RowData>>(
      stream: links,
      builder: (_, snap) {
        final data = snap.data;
        if (snap.hasError ||
            data == null ||
            data.metadata.isFromCache ||
            data.metadata.hasPendingWrites) {
          return const PageBody('Anak saya', [
            Text('Akses atau koneksi belum terkonfirmasi.'),
          ]);
        }

        final docs = data.docs;
        final current =
            docs.where((v) => v.id == child).firstOrNull ?? docs.firstOrNull;

        return PageBody('Anak saya', [
          if (current == null)
            const Text('Belum ada anak tertaut. Hubungi operator.'),
          for (final d in docs)
            ListTile(
              title: Text('${d.data()['name']} · ${d.id}'),
              selected: d.id == current?.id,
              onTap: () => setState(() => child = d.id),
            ),
          TextButton(
            onPressed: () async {
              final d = await chooseDay(context, selected!, today!);
              if (mounted && d != null) {
                setState(() {
                  selected = d;
                  follow = false;
                });
              }
            },
            child: Text('Riwayat · ${dateLabel(selected!)}'),
          ),
          TextButton(
            onPressed: () {
              follow = true;
              refresh();
            },
            child: const Text('Hari ini'),
          ),
          if (current != null)
            EntryCard(
              key: ValueKey('${current.id}/${dayKey(selected!)}'),
              ref: widget.s
                  .day(selected!)
                  .collection('entries')
                  .doc(current.id),
              link: current.data(),
            ),
        ]);
      },
    );
  }
}

class EntryCard extends StatefulWidget {
  const EntryCard({super.key, required this.ref, required this.link});

  final Ref ref;
  final RowData link;

  @override
  State<EntryCard> createState() => _EntryCard();
}

class _EntryCard extends State<EntryCard> {
  late final stream = widget.ref.snapshots(includeMetadataChanges: true);

  @override
  Widget build(
    BuildContext context,
  ) => StreamBuilder<DocumentSnapshot<RowData>>(
    stream: stream,
    builder: (_, snap) {
      final d = snap.data;
      if (snap.hasError ||
          d == null ||
          d.metadata.isFromCache ||
          d.metadata.hasPendingWrites) {
        return const Text(
          'Koneksi atau akses terputus. Status terkini belum tersedia.',
        );
      }

      final e = d.data();
      if (e == null) {
        return Text(
          '${widget.link['name']} · ${widget.link['group']} · Belum tercatat',
        );
      }

      return ExpansionTile(
        title: Text('Masuk pukul ${hour(e['at'])} WIB'),
        children: [
          Text(
            '${e['name']} · ${e['nis']} · Kelas ${e['group']} · ${status(e)}',
          ),
        ],
      );
    },
  );
}

class Report extends StatefulWidget {
  const Report(this.s, {super.key});

  final School s;

  @override
  State<Report> createState() => _Report();
}

class _Report extends State<Report> with Task<Report> {
  DateTime? date;
  DateTime? now;
  List<RowData> entries = [];
  List<RowData> missing = [];
  String group = '';
  bool ready = false;
  bool sessionExists = false;

  @override
  void initState() {
    super.initState();
    run(load);
  }

  Future<void> load() async {
    ready = false;
    now = await widget.s.today();
    date ??= now;

    final ref = widget.s.day(date!);
    sessionExists = (await ref.get(server)).exists;
    entries = (await widget.s.pages(ref.collection('entries')))
        .map((d) => d.data())
        .toList();
    entries.sort((a, b) => (a['at'] as Timestamp).compareTo(b['at']));

    missing = [];
    if (dayKey(date!) == dayKey(now!)) {
      final ids = entries.map((e) => e['nis']).toSet();
      missing =
          (await widget.s.pages(
                widget.s.students.where('active', isEqualTo: true),
              ))
              .where((d) => !ids.contains(d.id))
              .map((d) => {...d.data(), 'nis': d.id})
              .toList();
    }
    ready = true;
  }

  @override
  Widget build(BuildContext context) {
    final rows = entries
        .where((e) => group.isEmpty || e['group'] == group)
        .toList();
    final absent = missing
        .where((e) => group.isEmpty || e['group'] == group)
        .toList();
    final onTime = rows.where((e) => timely(e['at'], e['cut'])).length;

    return PageBody('Rekap masuk', [
      ...feedback,
      action('Muat ulang', load),
      if (date != null)
        action('Tanggal · ${dateLabel(date!)}', () async {
          final d = await chooseDay(context, date!, now!);
          if (d != null) {
            date = d;
            await load();
          }
        }),
      TextField(
        decoration: const InputDecoration(
          labelText: 'Filter kelas (kosong = semua)',
        ),
        onChanged: (v) => setState(() => group = v.trim()),
      ),
      if (ready && !busy) ...[
        if (!sessionExists) const Text('Sesi belum dibuka untuk tanggal ini.'),
        Text(
          'Tepat waktu $onTime · Terlambat ${rows.length - onTime} · Total ${rows.length}',
        ),
        action('Simpan rekap Excel', () async {
          final data = workbook([
            ['Tanggal', 'NIS', 'Nama', 'Kelas', 'Jam masuk WIB', 'Status'],
            for (final e in rows)
              [
                dateLabel(date!),
                e['nis'],
                e['name'],
                e['group'],
                hour(e['at']),
                status(e),
              ],
          ]);
          final suffix = safeName(group.isEmpty ? 'semua' : group);
          await saveBytes('rekap-${dayKey(date!)}-$suffix.xlsx', data);
        }),
        for (final e in rows)
          ListTile(
            title: Text('${e['nis']} · ${e['name']}'),
            subtitle: Text(
              '${e['group']} · ${hour(e['at'])} WIB · ${status(e)}',
            ),
          ),
        if (dayKey(date!) == dayKey(now!))
          ExpansionTile(
            title: Text('Belum tercatat hari ini · ${absent.length}'),
            children: [
              for (final e in absent)
                ListTile(
                  title: Text('${e['nis']} · ${e['name']} · ${e['group']}'),
                ),
            ],
          ),
      ],
    ]);
  }
}
