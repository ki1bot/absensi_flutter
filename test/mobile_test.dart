import 'package:absensi_flutter/main.dart';
import 'package:absensi_flutter/attendance.dart';
import 'package:absensi_flutter/dashboard.dart';
import 'package:absensi_flutter/store.dart';
import 'package:absensi_flutter/documents.dart';
import 'package:absensi_flutter/office.dart';
import 'package:absensi_flutter/academic.dart';
import 'package:absensi_flutter/ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

class Fixture extends School {
  Fixture(String role)
    : super('demo', {
        'role': role,
        'name': 'Sekolah Uji',
        'today': '2026-12-21',
        'member': 'Uji',
        'operator': 'Admin',
        'current': {'year': '2026-2027', 'zone': 7, 'end': 870, 'close': 720},
        'latest': {
          'year': '2026-2027',
          'zone': 7,
          'start': 420,
          'end': 870,
          'close': 720,
          'weekdays': [1, 2, 3, 4, 5],
          'grace': 5,
        },
        'scan': role == 'gate' || role == 'admin',
        'correct': role == 'admin',
        'rooms': [
          {
            'year': '2026-2027',
            'group': '7A',
            'active': true,
            'name': 'Kelas tujuh',
          },
        ],
        'plan': 'Uji coba',
        'remaining': 6,
        'until': 1800000000000,
        'years': ['2026-2027'],
        'session': {'academic': false, 'open': false, 'checkout': false},
      });
  @override
  Future<void> refresh() async {}
  @override
  Future<RowData> call(String op, [RowData data = const {}]) async => {
    'active': 1,
    'session': {'academic': true, 'open': true},
    'items': [],
    'rows': [
      {
        'name': 'Siswa Uji',
        'nis': '001',
        'group': '7A',
        'day': '2026-12-21',
        'status': 'Tepat waktu',
        'arrival': '06:45:00',
        'departure': '',
        'zone': 7,
      },
    ],
  };
  @override
  Future<List<RowData>> students() async => [
    {'name': 'Siswa Uji', 'nis': '001', 'group': '7A', 'active': true},
  ];
}

void main() {
  test('Persentase dan status, termasuk penyebut kosong', () {
    expect(percent(1, 2), '50.0%');
    expect(percent(0, 0), '—');
    final result = totals([
      {'status': 'Terlambat', 'departure': '14:31:00'},
      {'status': 'Izin', 'departure': ''},
    ]);
    expect(result['Pulang'], 1);
    expect(result['Izin'], 1);
    expect(result['Terlambat'], 1);
    expect(minutes('07:05'), 425);
    expect(() => minutes('24:00'), throwsFormatException);
  });
  test(
    'Templat target dan 1.000 baris dengan kelas aktif, NISN, email wali',
    () {
      final values = [
        template,
        for (int i = 0; i < 1000; i++)
          ['00$i', '0123456789', 'Siswa $i', '7A', 'wali@example.org'],
        ['9991', '', 'Anak', '8A', ''],
        ['9992', 'xx', 'Anak', '7A', ''],
        ['9993', '', 'Anak', '7A', 'salah'],
      ];
      final result = preview(workbook(values), {}, groups: {'7A'});
      expect(result.where((r) => r.kind == 'Baru').length, 1000);
      expect(result.last.kind, 'Tidak valid');
      expect(result.first.nisn, '0123456789');
      expect(result.first.parent, 'wali@example.org');
    },
  );
  for (final width in [320, 360, 412, 600]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('Layout $width dp skala $scale', (tester) async {
        tester.view.physicalSize = Size(width.toDouble(), 760);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        Future<void> show(Widget page) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: appTheme(),
              home: MediaQuery(
                data: MediaQueryData(
                  size: Size(width.toDouble(), 760),
                  textScaler: TextScaler.linear(scale),
                ),
                child: page,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        final s = Fixture('admin');
        await show(const Account());
        await tester.enterText(
          find.byType(TextFormField).first,
          'admin@example.org',
        );
        await tester.scrollUntilVisible(
          find.text('Daftarkan sekolah'),
          180,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await Scrollable.ensureVisible(
          tester.element(find.text("Daftarkan sekolah")),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Daftarkan sekolah'));
        await tester.pumpAndSettle();
        expect(find.text('Daftar sekolah'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
        for (final page in <Widget>[
          const Registration('school', ''),
          Students(s),
          StudentForm(s),
          ImportPage(s),
          AcademicPage(s),
          Gate(s),
          Report(s, period: true),
          Management(s, 'payments'),
          for (final role in roles.keys)
            Home(
              Fixture(role),
              pushEnabled: false,
              change: () {},
              key: ValueKey(role),
            ),
        ]) {
          await show(page);
          if (find.byType(ListView).evaluate().isNotEmpty) {
            await tester.drag(
              find.byType(ListView).first,
              const Offset(0, -550),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
