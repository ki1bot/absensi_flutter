import 'dart:typed_data';

import 'package:excel/excel.dart' as x;
import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:printing/printing.dart';
import 'package:archive/archive.dart';

import 'store.dart';

typedef ImportRow = ({
  int line,
  String nis,
  String nisn,
  String parent,
  String name,
  String group,
  String kind,
  String reason,
});

List<ImportRow> preview(
  Uint8List bytes,
  Map<String, RowData> existing, {
  Set<String>? groups,
  String? year,
}) {
  if (bytes.length > 5 * 1024 * 1024) {
    throw const FormatException('Batas ukuran berkas 5 MB.');
  }
  final archive = ZipDecoder().decodeBytes(bytes);
  if (archive.length > 300 ||
      archive.fold<int>(0, (s, f) => s + f.size) > 25 * 1024 * 1024 ||
      archive.findFile('xl/workbook.xml') == null) {
    throw const FormatException('Struktur XLSX tidak didukung.');
  }
  final book = x.Excel.decodeBytes(bytes);
  if (book.tables.isEmpty) {
    throw const FormatException('Lembar pertama tidak ditemukan.');
  }

  final rows = book.tables.values.first.rows;
  if (rows.isEmpty) throw const FormatException('Lembar kosong.');

  String text(x.Data? c) =>
      c?.value is x.TextCellValue ? c!.value.toString().trim() : '';

  final headers = rows.first
      .map(
        (c) => text(c).toLowerCase() == 'nama siswa'
            ? 'nama'
            : text(c).toLowerCase(),
      )
      .toList();
  final columns = ['nis', 'nama', 'kelas'].map((h) {
    if (headers.where((v) => v == h).length != 1) {
      throw FormatException('Kolom $h wajib ada tepat satu kali pada baris 1.');
    }
    return headers.indexOf(h);
  }).toList();

  for (final h in ['nisn', 'email orang tua']) {
    if (headers.where((v) => v == h).length > 1) {
      throw FormatException('Kolom $h ganda.');
    }
  }
  if (rows.length > 5001) {
    throw const FormatException('Maksimal 5.000 baris per berkas.');
  }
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

    x.Data? cell(String key) {
      final j = headers.indexOf(key);
      return j < 0 || j >= cells.length ? null : cells[j];
    }

    final nisn = text(cell('nisn')),
        parent = text(cell('email orang tua')).toLowerCase();
    var reason = '';
    var kind = 'Baru';

    if (!RegExp(r'^[0-9]{1,32}$').hasMatch(n)) {
      reason = 'NIS harus berupa sel teks berisi 1–32 digit.';
    } else if (seen.containsKey(n)) {
      reason = 'NIS ganda dengan baris ${seen[n]}.';
    } else if ([name, group].any((v) => v.isEmpty || v.length > 140)) {
      reason = 'Nama dan kelas wajib berupa teks 1–140 karakter.';
    }

    if (reason.isEmpty) {
      if (groups != null && !groups.contains(group)) {
        reason = 'Kode kelas tidak aktif.';
      } else if (cell('nisn')?.value != null &&
              !RegExp(r'^(\d{10})?$').hasMatch(nisn) ||
          cell('nisn')?.value != null &&
              cell('nisn')?.value is! x.TextCellValue) {
        reason = 'NISN harus berupa teks 10 digit.';
      } else if ((cell('email orang tua')?.value != null &&
              cell('email orang tua')?.value is! x.TextCellValue) ||
          parent.isNotEmpty &&
              (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(parent) ||
                  parent.length > 254)) {
        reason = 'Email wali tidak valid.';
      }
    }
    seen.putIfAbsent(n, () => i + 1);

    if (reason.isNotEmpty) {
      kind = 'Tidak valid';
    } else if (existing.containsKey(n)) {
      final old = existing[n]!;
      kind =
          old['name'] == name &&
              old['group'] == group &&
              (old['parent'] ?? '') == parent &&
              (old['nisn'] ?? '') == nisn &&
              (year == null ||
                  old['year'] == year &&
                      old['active'] == true &&
                      old['token'] != null)
          ? 'Identik'
          : 'Konflik';
      if (kind == 'Konflik') {
        reason = 'Edit siswa atau koreksi sumber, lalu ulangi.';
      }
    }

    result.add((
      line: i + 1,
      nis: n,
      nisn: nisn,
      parent: parent,
      name: name,
      group: group,
      kind: kind,
      reason: reason,
    ));
  }
  return result;
}

Future<void> saveBytes(String filename, Uint8List data) async {
  final path = await FilePicker.platform.saveFile(
    dialogTitle: 'Simpan di perangkat',
    fileName: filename,
    bytes: data,
  );
  if (path == null) throw const Failure("Penyimpanan dibatalkan.");
}

Uint8List workbook(List<List<String>> rows) {
  final book = x.Excel.createExcel();
  final sheet = book[book.getDefaultSheet()!];

  for (final row in rows) {
    sheet.appendRow(row.map((v) => x.TextCellValue(v)).toList());
  }

  return Uint8List.fromList(book.encode()!);
}

Future<void> saveCards(
  List<RowData> cards,
  String filename, {
  bool printNow = false,
}) async {
  if (cards.isEmpty) throw const Failure('Tidak ada kartu untuk dicetak.');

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

  final bytes = await pdf.save();
  if (printNow) {
    final done = await Printing.layoutPdf(
      name: filename,
      onLayout: (_) async => bytes,
    );
    if (!done) {
      throw const Failure('Cetak dibatalkan atau layanan tidak tersedia.');
    }
  } else {
    await saveBytes(filename, bytes);
  }
}
