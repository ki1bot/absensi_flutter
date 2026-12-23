import 'dart:typed_data';

import 'package:excel/excel.dart' as x;
import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'store.dart';

typedef ImportRow = ({
  int line,
  String nis,
  String name,
  String group,
  String kind,
  String reason,
});

List<ImportRow> preview(Uint8List bytes, Map<String, RowData> existing) {
  final book = x.Excel.decodeBytes(bytes);
  if (book.tables.isEmpty) {
    throw const FormatException('Lembar pertama tidak ditemukan.');
  }

  final rows = book.tables.values.first.rows;
  if (rows.isEmpty) throw const FormatException('Lembar kosong.');

  String text(x.Data? c) =>
      c?.value is x.TextCellValue ? c!.value.toString().trim() : '';

  final headers = rows.first.map((c) => text(c).toLowerCase()).toList();
  final columns = ['nis', 'nama', 'kelas'].map((h) {
    if (headers.where((v) => v == h).length != 1) {
      throw FormatException('Kolom $h wajib ada tepat satu kali pada baris 1.');
    }
    return headers.indexOf(h);
  }).toList();

  final result = <ImportRow>[];
  final seen = <String, int>{};

  for (var i = 1; i < rows.length; i++) {
    final cells = rows[i];
    if (cells.every((c) => (c?.value?.toString().trim() ?? '').isEmpty)) {
      continue;
    }

    final values = columns
        .map((j) => j < cells.length ? text(cells[j]) : '')
        .toList();
    final [n, name, group] = values;

    var reason = '';
    var kind = 'Baru';

    if (!RegExp(r'^[0-9]{1,32}$').hasMatch(n)) {
      reason = 'NIS harus berupa sel teks berisi 1–32 digit.';
    } else if (seen.containsKey(n)) {
      reason = 'NIS ganda dengan baris ${seen[n]}.';
    } else if ([name, group].any((v) => v.isEmpty || v.length > 140)) {
      reason = 'Nama dan kelas wajib berupa teks 1–140 karakter.';
    }

    seen.putIfAbsent(n, () => i + 1);

    if (reason.isNotEmpty) {
      kind = 'Tidak valid';
    } else if (existing.containsKey(n)) {
      final old = existing[n]!;
      kind = old['name'] == name && old['group'] == group
          ? 'Identik'
          : 'Konflik';
      if (kind == 'Konflik') {
        reason = 'Edit siswa atau koreksi sumber, lalu ulangi.';
      }
    }

    result.add((
      line: i + 1,
      nis: n,
      name: name,
      group: group,
      kind: kind,
      reason: reason,
    ));
  }
  return result;
}

Future<void> writeImport(
  School school,
  List<ImportRow> rows,
  void Function(int) progress,
) async {
  if (rows.any((r) => r.kind != 'Baru' && r.kind != 'Identik')) {
    throw StateError('Selesaikan semua kesalahan pratinjau.');
  }

  var done = 0;
  while (done < rows.length) {
    final batch = rows.skip(done).take(8).toList();

    await school.db.runTransaction((tx) async {
      final fresh = <ImportRow>[];

      for (final r in batch) {
        final p = (await tx.get(school.students.doc(r.nis))).data();
        if (p == null) {
          fresh.add(r);
        } else if (p['name'] != r.name || p['group'] != r.group) {
          throw StateError(
            'Konflik pada baris ${r.line}, NIS ${r.nis}. Periksa ulang.',
          );
        }
      }

      for (final r in fresh) {
        tx.set(school.students.doc(r.nis), {
          'name': r.name,
          'group': r.group,
          'active': true,
          'token': null,
        });
      }
    });

    done += batch.length;
    progress(done);
  }
}

Future<void> saveBytes(String filename, Uint8List data) async {
  await FilePicker.platform.saveFile(
    dialogTitle: 'Simpan di perangkat',
    fileName: filename,
    bytes: data,
  );
}

Uint8List workbook(List<List<String>> rows) {
  final book = x.Excel.createExcel();
  final sheet = book[book.getDefaultSheet()!];

  for (final row in rows) {
    sheet.appendRow(row.map((v) => x.TextCellValue(v)).toList());
  }

  return Uint8List.fromList(book.encode()!);
}

Future<void> saveCards(List<RowData> cards, String filename) async {
  if (cards.isEmpty) throw StateError('Tidak ada kartu untuk dicetak.');

  final pdf = pw.Document();
  for (var i = 0; i < cards.length; i += 6) {
    final page = cards.skip(i).take(6).toList();

    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (_) => pw.Wrap(
          spacing: 8,
          runSpacing: 8,
          children: page
              .map(
                (p) => pw.Container(
                  width: 232,
                  height: 210,
                  padding: const pw.EdgeInsets.all(8),
                  decoration: pw.BoxDecoration(border: pw.Border.all()),
                  child: pw.Column(
                    mainAxisAlignment: pw.MainAxisAlignment.center,
                    children: [
                      pw.BarcodeWidget(
                        barcode: pw.Barcode.qrCode(),
                        data: p['token'],
                        width: 100,
                        height: 100,
                      ),
                      pw.SizedBox(height: 6),
                      pw.Text(p['name'], maxLines: 2),
                      pw.Text('NIS ${p['nis']}'),
                      pw.Text('Kelas ${p['group']}', maxLines: 2),
                    ],
                  ),
                ),
              )
              .toList(),
        ),
      ),
    );
  }

  await saveBytes(filename, await pdf.save());
}
