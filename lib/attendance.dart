import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:flutter/foundation.dart';

import 'documents.dart';
import 'store.dart';
import 'ui.dart';

class Gate extends StatefulWidget {
  const Gate(this.s, {super.key});
  final School s;
  @override
  State<Gate> createState() => _Gate();
}

class _Gate extends State<Gate> with Task<Gate> {
  final camera = MobileScannerController(formats: [BarcodeFormat.qrCode]);
  String mode = 'arrival';
  RowData? pending, result;
  bool ready = false;
  @override
  void initState() {
    super.initState();
    run(prepare);
  }

  @override
  void dispose() {
    camera.dispose();
    super.dispose();
  }

  Future<void> prepare() async {
    ready = false;
    result = null;
    pending = null;
    await widget.s.refresh();
    final s = widget.s.info;
    if (s['scan'] != true) {
      throw const Failure('Hak pemindaian tidak aktif.');
    }
    if (s['remaining'] == 0) {
      throw const Failure('Langganan berakhir. Hubungi admin sekolah.');
    }
    if (!s['session']['academic']) {
      throw const Failure('Hari ini di luar kalender sekolah.');
    }
    if (s["session"]["checkout"] == true) mode = "departure";
    ready = true;
  }

  Future<void> send() async {
    try {
      result = await widget.s.call('scan', pending!);
      pending = null;
    } on Failure catch (e) {
      if (!e.uncertain) pending = null;
      rethrow;
    }
  }

  void read(BarcodeCapture capture) {
    final code = capture.barcodes.firstOrNull?.rawValue;
    if (!mounted ||
        !ready ||
        busy ||
        code == null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    ready = false;
    pending = {
      'day': widget.s.today,
      'token': code,
      'request': requestId(),
      'mode': mode,
    };
    run(send);
  }

  @override
  Widget build(BuildContext context) {
    final row = result?['row'];
    final arrival = mode == 'arrival';
    final modeLabel = arrival ? 'Masuk' : 'Pulang';
    final session = widget.s.info['session'];
    final open = session[arrival ? 'open' : 'checkout'] == true;
    return PageBody('Pindai kartu', [
      Panel(
        padding: 16,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.s.info['name'],
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(dateLabel(widget.s.today)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final entry in {
                  'arrival': 'Masuk',
                  'departure': 'Pulang',
                }.entries)
                  ChoiceChip(
                    label: Text(entry.value),
                    selected: mode == entry.key,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    onSelected: !ready || busy
                        ? null
                        : (_) => setState(() => mode = entry.key),
                  ),
              ],
            ),
          ],
        ),
      ),
      if (busy)
        InlineNotice(
          pending == null ? 'Memeriksa sesi…' : 'Memeriksa kartu di server…',
          live: true,
        ),
      ...feedback,
      if (ready && open) ...[
        const InlineNotice(
          'Arahkan kamera ke QR siswa.',
          icon: Icons.qr_code_scanner,
        ),
        LayoutBuilder(
          builder: (context, constraints) => ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: SizedBox(
              height: math.min(constraints.maxWidth, 400),
              child: MobileScanner(
                controller: camera,
                onDetect: read,
                overlayBuilder: (_, preview) => Center(
                  child: IgnorePointer(
                    child: Container(
                      width: preview.biggest.shortestSide * 0.64,
                      height: preview.biggest.shortestSide * 0.64,
                      decoration: BoxDecoration(
                        border: Border.all(color: Colors.white, width: 2),
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                errorBuilder: (_, error) => ColoredBox(
                  color: textPrimary,
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.no_photography_outlined,
                            color: Colors.white,
                            size: 28,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Kamera tidak tersedia. Izinkan akses Kamera untuk Absensi Siswa di Pengaturan Android, lalu buka kembali pemindai.',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: Colors.white),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        ValueListenableBuilder(
          valueListenable: camera,
          builder: (_, state, _) => state.torchState == TorchState.unavailable
              ? const SizedBox.shrink()
              : action(
                  state.torchState == TorchState.on
                      ? 'Matikan senter'
                      : 'Nyalakan senter',
                  () async {
                    await camera.toggleTorch();
                  },
                  icon: state.torchState == TorchState.on
                      ? Icons.flashlight_off_outlined
                      : Icons.flashlight_on_outlined,
                ),
        ),
      ] else if (ready)
        InlineNotice(
          arrival
              ? 'Sesi masuk ditutup.'
              : 'Sesi pulang dimulai pukul ${minuteLabel(widget.s.info['current']['end'])}.',
          tone: NoticeTone.warning,
        ),
      if (row != null)
        Semantics(
          liveRegion: true,
          child: Panel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                InlineNotice(
                  '$modeLabel ${result!['duplicate'] ? 'sudah tercatat' : 'berhasil'}',
                  tone: result!['duplicate'] == true
                      ? NoticeTone.info
                      : NoticeTone.success,
                ),
                const SizedBox(height: 12),
                heading(row['name']),
                Text('Kelas ${row['group']} · NIS ${row['nis']}'),
                const SizedBox(height: 8),
                Text('$modeLabel ${row[mode]} · ${row["status"]}'),
              ],
            ),
          ),
        ),
      if (!busy && (!ready || !open))
        primary(
          pending != null
              ? 'Periksa kembali di server'
              : row != null
              ? 'Pindai berikutnya'
              : 'Periksa sesi',
          pending != null ? send : prepare,
        ),
    ]);
  }
}

const statuses = [
  'Tepat waktu',
  'Terlambat',
  'Menunggu',
  'Izin',
  'Sakit',
  'Alpa',
];
Map<String, int> totals(List<RowData> list) => {
  for (final status in statuses)
    status: list.where((e) => e['status'] == status).length,
  'Pulang': list.where((e) => e['departure'] != '').length,
};
String percent(int n, int d) =>
    d == 0 ? '—' : '${(n / d * 100).toStringAsFixed(1)}%';
Widget stats(List<RowData> list, int active) {
  final count = totals(list), late = count['Terlambat']!;
  final present = count['Tepat waktu']! + late;
  return Builder(
    builder: (context) => Panel(
      child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        heading('Ringkasan kehadiran'),
        Text(
          percent(present, list.length),
          style: Theme.of(context).textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
            color: brandColor,
          ),
        ),
        Text('$present dari ${list.length} jadwal hadir'),
        if (list.isNotEmpty) ...[
          const SizedBox(height: 10),
          LinearProgressIndicator(
            value: present / list.length,
            minHeight: 6,
            semanticsLabel: 'Persentase kehadiran',
          ),
        ],
        const SizedBox(height: 8),
        Text('$active siswa aktif · Terlambat ${percent(late, present)}'),
        const SizedBox(height: 16),
        const Divider(),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, c) {
            final columns =
                c.maxWidth >= 300 * MediaQuery.textScalerOf(context).scale(1)
                ? 3
                : 2;
            return Wrap(
              runSpacing: 12,
              children: [
                for (final e in count.entries)
                  SizedBox(
                    width: c.maxWidth / columns,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${e.value}',
                          style: const TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          e.key == 'Menunggu' ? 'Belum tercatat' : e.key,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
      ],
      ),
    ),
  );
}

Widget attendanceLine(RowData r, {VoidCallback? tap}) {
  final status = r['status'];
  final (icon, color) = switch (status) {
    'Tepat waktu' => (Icons.check_circle_outline, const Color(0xff166534)),
    'Terlambat' => (Icons.schedule, const Color(0xff92400e)),
    'Alpa' => (Icons.cancel_outlined, const Color(0xffb91c1c)),
    'Izin' => (Icons.event_note_outlined, const Color(0xff1d4ed8)),
    'Sakit' => (Icons.medical_services_outlined, const Color(0xff1d4ed8)),
    _ => (Icons.hourglass_empty, textSecondary),
  };
  return line(
    r['name'],
    'Kelas ${r['group']} · NIS ${r['nis']} · ${dateLabel(r['day'])}\n'
        '${status == 'Menunggu' ? 'Belum tercatat' : status} · ${zone(r['zone'])}\n'
        'Masuk ${r['arrival'] == '' ? '—' : r['arrival']}  '
        'Pulang ${r['departure'] == '' ? '—' : r['departure']}',
    icon: icon,
    accent: color,
    tap: tap,
  );
}

class Report extends StatefulWidget {
  const Report(
    this.s, {
    this.dashboard = false,
    this.nis,
    this.day,
    this.period = false,
    super.key,
  });
  final School s;
  final bool dashboard, period;
  final String? nis, day;
  @override
  State<Report> createState() => _Report();
}

class _Report extends State<Report> with Task<Report> {
  School get s => widget.s;
  late String day = widget.day ?? s.today;
  late String period = widget.period ? 'month' : 'day';
  String group = '', status = '', query = '';
  int active = 0, limit = 40;
  List<RowData> data = [], children = [];
  Timer? timer;
  RowData session = {};
  bool get overview => !s.guardian && !s.officer;
  @override
  void initState() {
    super.initState();
    run(load);
    if (widget.dashboard) {
      timer = Timer.periodic(Duration(seconds: s.guardian ? 30 : 90), (_) {
        if (ModalRoute.of(context)?.isCurrent == true &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed) {
          run(load);
        }
      });
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  RowData range() {
    final d = DateTime.parse(day), today = DateTime.parse(s.today);
    final from = switch (period) {
      'week' => d.subtract(Duration(days: d.weekday - 1)),
      'month' => DateTime(d.year, d.month),
      _ => d,
    };
    final to = switch (period) {
      'week' => from.add(const Duration(days: 6)),
      'month' => DateTime(d.year, d.month + 1, 0),
      _ => d,
    };
    return {
      'from': iso(from),
      'to': iso(to.isAfter(today) ? today : to),
      if (group.isNotEmpty) 'group': group,
      if (widget.nis != null) 'nis': widget.nis,
    };
  }

  Future<void> load() async {
    children = [];
    data = [];
    session = {};
    limit = 40;
    final today = s.today;
    await s.refresh();
    if (widget.dashboard && day == today) day = s.today;
    final result = await s.call('report', range());
    data = rows(result['rows']);
    children = rows(result['children']);
    active = result['active'];
    session = result['session'];
  }

  Future<void> detail(RowData r) async {
    if (s.info['correct'] == true) {
      await visit(context, Correct(s, r));
    } else {
      await visit(
        context,
        Report(s, nis: r['nis'], day: r['day'], period: true),
      );
    }
    if (mounted) await load();
  }

  List<RowData> filter(List<RowData> list) => list
      .where(
        (r) =>
            (status == '' || r['status'] == status) &&
            '${r["name"]} ${r["nis"]}'.toLowerCase().contains(query),
      )
      .toList();
  Future<void> export() async {
    final verified = filter(rows((await s.call('report', range()))['rows']));
    if (verified.isEmpty) {
      throw const Failure('Tidak ada baris untuk diekspor.');
    }
    final bytes = await compute(workbook, [
      [
        'Tanggal',
        'NIS',
        'Nama',
        'Kelas',
        'Tahun ajaran',
        'Zona',
        'Masuk',
        'Pulang',
        'Status',
      ],
      for (final r in verified)
        [
          for (final k in ['day', 'nis', 'name', 'group', 'year'])
            r[k] as String,
          zone(r['zone']),
          r['arrival'] as String,
          r['departure'] as String,
          r['status'] as String,
        ],
    ]);
    await saveBytes('Absensi-${range()["from"]}-${range()["to"]}.xlsx', bytes);
    message = 'Laporan disimpan.';
  }

  @override
  Widget build(BuildContext context) {
    final dash = widget.dashboard;
    final list = dash && overview
        ? data
              .where((r) => r['arrival'] != '' || r['departure'] != '')
              .take(6)
              .toList()
        : filter(data);
    final info = s.info;
    final span = range();
    final filters = {
      '': 'Semua kelas',
      for (final r in s.rooms) r['group'] as String: r['group'] as String,
    };
    return PageBody(
      dash
          ? 'Beranda'
          : widget.nis != null
          ? 'Riwayat siswa'
          : widget.period
          ? 'Laporan'
          : 'Kehadiran',
      [
        if (dash) ...[
          heading(info['name']),
          Text(
            '${roles[s.role]} · ${dateLabel(day)} · ${zone(info['current']['zone'])}',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
              color: textSecondary,
            ),
          ),
          if (!s.guardian && session.isNotEmpty)
            InlineNotice(
              session['academic'] != true
                  ? 'Tidak ada sesi pada tanggal ini'
                  : session['open'] == true
                  ? 'Masuk dibuka hingga ${minuteLabel(info['current']['close'])}'
                  : session['checkout'] == true
                  ? 'Sesi pulang dibuka'
                  : 'Sesi masuk ditutup',
              icon: Icons.schedule,
            ),
          if (s.admin && info['remaining'] <= 3)
            InlineNotice(
              info['remaining'] == 0
                  ? 'Masa layanan berakhir. Buka Akun → Langganan untuk memperpanjang.'
                  : 'Layanan tersisa ${info["remaining"]} hari. Perpanjang melalui Akun → Langganan.',
              tone: NoticeTone.warning,
            ),
          if (s.admin && info['current']['year'] == '')
            const InlineNotice(
              'Buka Akun → Akademik untuk mengaktifkan tahun ajaran dan menambah kelas.',
              icon: Icons.calendar_month_outlined,
            ),
          if (info['scan'] == true)
            primary('Pindai kartu', () async {
              await visit(context, Gate(s));
              if (mounted) await load();
            }, icon: Icons.qr_code_scanner),
        ],
        ...feedback,
        if (!dash && !s.officer)
          select(
            'Periode',
            {'day': 'Harian', 'week': 'Mingguan', 'month': 'Bulanan'},
            period,
            (v) {
              if (!busy) {
                run(() async {
                  period = v;
                  await load();
                });
              }
            },
          ),
        if (!dash || overview)
          action(
            span['from'] == span['to']
                ? 'Tanggal · ${dateLabel(day)}'
                : '${dateLabel(span["from"])} – ${dateLabel(span["to"])}',
            () async {
              final d = await pickDay(context, day, s.today);
              if (d != null) {
                day = d;
                await load();
              }
            },
            icon: Icons.calendar_today_outlined,
          ),
        if (overview && widget.nis == null)
          select('Kelas', filters, group, (v) {
            if (!busy) {
              run(() async {
                group = v;
                await load();
              });
            }
          }),
        if (overview && session.isNotEmpty) stats(data, active),
        if (s.officer) Text('${data.length} siswa dipindai oleh Anda'),
        if (!dash && !s.officer) ...[
          field(
            'Nama atau NIS',
            (v) => setState(() => query = v.trim().toLowerCase()),
          ),
          select(
            'Status',
            {'': 'Semua status', for (final v in statuses) v: v},
            status,
            (v) => setState(() => status = v),
          ),
          if (overview && list.isNotEmpty)
            primary('Ekspor Excel', export, icon: Icons.file_download_outlined),
          if (info['correct'] == true)
            Text(
              'Pilih siswa untuk mencatat manual atau mengoreksi absensi.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
        ],
        if (dash) heading(s.guardian ? 'Anak saya' : 'Aktivitas terbaru'),
        if (dash && s.guardian)
          for (final child in children.where(
            (p) => !data.any((r) => r['nis'] == p['nis']),
          ))
            line(
              child['name'],
              'Kelas ${child['group']} · Tidak ada jadwal',
              tap: () => run(() => detail({...child, 'day': day})),
            ),
        if (list.isEmpty && !busy && (!dash || children.isEmpty))
          InlineNotice(
            s.guardian
                ? 'Belum ada jadwal atau anak terhubung pada periode ini.'
                : 'Belum ada catatan yang sesuai.',
            icon: Icons.event_busy_outlined,
          ),
        for (final r in list.take(limit))
          attendanceLine(
            r,
            tap:
                busy ||
                    s.officer ||
                    widget.nis != null && info['correct'] != true
                ? null
                : () => run(() => detail(r)),
          ),
        if (list.length > limit)
          action('Tampilkan lagi', () async {
            limit += 40;
          }),
        if (s.admin && dash && day == s.today && session['open'] == true)
          action('Tutup sesi masuk', () async {
            if (await ask(
                  context,
                  'Tutup dan tetapkan alpa untuk siswa yang belum hadir?',
                  [],
                ) ==
                null) {
              return;
            }
            await s.call('close');
            await load();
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

class Correct extends StatefulWidget {
  const Correct(this.s, this.row, {super.key});
  final School s;
  final RowData row;
  @override
  State<Correct> createState() => _Correct();
}

class _Correct extends State<Correct> with Task<Correct> {
  late final r = widget.row;
  String status = 'Hadir', reason = '';
  late String arrival = short(r['arrival']), departure = short(r['departure']);
  String short(String t) => t.isEmpty ? '' : t.substring(0, 5);
  @override
  Widget build(BuildContext context) => PageBody('Koreksi', [
    attendanceLine(r),
    Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          select(
            'Catatan baru',
            {
              'Hadir': 'Hadir',
              'Izin': 'Izin',
              'Sakit': 'Sakit',
              'Kosong': 'Batalkan catatan',
              if (widget.s.admin) 'Pulang saja': 'Pulang tanpa masuk',
            },
            status,
            (v) => setState(() => status = v),
          ),
          if (status == 'Hadir') ...[
            const SizedBox(height: 16),
            field('Masuk (HH:MM)', (v) => arrival = v, initial: arrival),
          ],
          if (['Hadir', 'Pulang saja'].contains(status)) ...[
            const SizedBox(height: 16),
            field('Pulang (HH:MM)', (v) => departure = v, initial: departure),
          ],
          const SizedBox(height: 16),
          field('Alasan wajib', (v) => reason = v.trim()),
          for (final widget in feedback)
            Padding(padding: const EdgeInsets.only(top: 12), child: widget),
          const SizedBox(height: 20),
          primary('Simpan koreksi', () async {
            if (reason.isEmpty) throw const Failure('Isi alasan perubahan.');
            final patch = {
              'day': r['day'],
              'nis': r['nis'],
              'rev': r['rev'],
              'status': status,
              'arrival': status == 'Hadir' ? minutes(arrival) : null,
              'departure':
                  ['Hadir', 'Pulang saja'].contains(status) &&
                      departure.isNotEmpty
                  ? minutes(departure)
                  : null,
              'reason': reason,
            };
            if (await ask(context, 'Simpan perubahan ke riwayat audit?', []) ==
                null) {
              return;
            }
            await widget.s.call('correct', patch);
            if (context.mounted) Navigator.pop(context);
          }),
        ],
      ),
    ),
  ]);
}
