import 'dart:typed_data';

import 'package:absensi_flutter/documents.dart';
import 'package:absensi_flutter/main.dart';
import 'package:excel/excel.dart' as x;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Layar awal menampilkan masuk dan kedua jenis pendaftaran', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: Account()));

    expect(find.text('Masuk'), findsOneWidget);
    expect(find.text('Reset kata sandi'), findsOneWidget);
    for (final (label, screen) in [
      ('Daftarkan sekolah', 'Daftar sekolah'),
      ('Daftar sebagai petugas atau wali', 'Daftar akun'),
    ]) {
      final target = find.text(label);
      await tester.scrollUntilVisible(
        target,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await Scrollable.ensureVisible(tester.element(target), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
      expect(find.text(screen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
    }
  });

  test('312 NIS dapat diimpor ulang, termasuk NIS dengan nol awal', () {
    final data = <List<String>>[
      ['NIS', 'Nama', 'Kelas'],
      ['1', 'Ayu', '7A'],
      ['01', 'Ayu', '7A'],
      for (var i = 2; i < 312; i++) [i.toString(), 'Siswa $i', '7B'],
    ];
    final bytes = workbook(data);
    final rows = preview(bytes, {});

    expect(rows.length, 312);
    expect(rows.every((r) => r.kind == 'Baru'), isTrue);

    final existing = {
      for (final r in rows) r.nis: {'name': r.name, 'group': r.group},
    };
    expect(preview(bytes, existing).every((r) => r.kind == 'Identik'), isTrue);

    final duplicate = preview(workbook([...data, data[1]]), {}).last;
    expect(duplicate.kind, 'Tidak valid');
    expect(duplicate.reason, contains('baris 2'));
  });

  test('Sel angka ditolak dan teks mirip rumus tetap literal di Excel', () {
    final book = x.Excel.createExcel();
    final sheet = book[book.getDefaultSheet()!];

    sheet.appendRow(['NIS', 'Nama', 'Kelas'].map(x.TextCellValue.new).toList());
    sheet.appendRow([
      x.IntCellValue(127),
      x.TextCellValue('Ayu'),
      x.TextCellValue('7A'),
    ]);

    expect(
      preview(Uint8List.fromList(book.encode()!), {}).single.kind,
      'Tidak valid',
    );

    final output = x.Excel.decodeBytes(
      workbook([
        ['00127', '=1+1', '7A'],
      ]),
    );
    final cells = output.tables.values.first.rows.single;

    expect(cells[0]!.value.toString(), '00127');
    expect(cells[1]!.value, isA<x.TextCellValue>());
    expect(cells[1]!.value.toString(), '=1+1');
  });
}
