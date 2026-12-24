import 'dart:convert';
import 'dart:math';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show appFlavor;
import 'package:http/http.dart' as http;

typedef RowData = Map<String, dynamic>;
List<RowData> rows(dynamic data) => List<RowData>.from(data ?? []);
const emulator = kDebugMode && appFlavor == 'local';
FirebaseAuth get auth => FirebaseAuth.instance;
String two(int n) => n.toString().padLeft(2, '0');
String iso(DateTime d) => d.toIso8601String().substring(0, 10);
String dateLabel(String d) => d.split('-').reversed.join('/');
String stamp(int ms) =>
    DateTime.fromMillisecondsSinceEpoch(ms).toString().substring(0, 16);
String minuteLabel(int m) => '${two(m ~/ 60)}:${two(m % 60)}';
String zone(int z) => const {7: 'WIB', 8: 'WITA', 9: 'WIT'}[z]!;
int minutes(String input) {
  if (!RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(input)) {
    throw const FormatException('Gunakan jam 24 jam, misalnya 07:00.');
  }
  final parts = input.split(':').map(int.parse);
  return parts.first * 60 + parts.last;
}

const roles = {
  'admin': 'Admin sekolah',
  'guardian': 'Orang tua / wali',
  'principal': 'Kepala sekolah',
  'teacher': 'Guru',
  'gate': 'Petugas absensi',
  'super': 'Super Admin',
};
String requestId() {
  final random = Random.secure();
  return List.generate(16, (_) => two(random.nextInt(100))).join();
}

class Failure implements Exception {
  final String message;
  final bool uncertain;
  const Failure(this.message, {this.uncertain = false});
  @override
  String toString() => message;
}

String explain(Object e) {
  if (e is Failure) return e.message;
  if (e is FormatException) return e.message;
  if (e is FirebaseAuthException) {
    return switch (e.code) {
      'too-many-requests' => 'Terlalu banyak percobaan. Tunggu sebentar.',
      'network-request-failed' => 'Koneksi terputus. Coba lagi.',
      'invalid-email' => 'Periksa alamat email.',
      _ => 'Periksa email dan kata sandi atau pulihkan akun.',
    };
  }
  return 'Proses belum berhasil. Periksa koneksi dan coba lagi.';
}

Future<RowData> api(String op, [RowData data = const {}]) async {
  final project = Firebase.app().options.projectId;
  final url = emulator
      ? 'http://10.0.2.2:5001/demo-absensi/asia-southeast2/api'
      : 'https://asia-southeast2-$project.cloudfunctions.net/api';
  try {
    final token = op == 'request' || op == 'activate'
        ? null
        : await auth.currentUser?.getIdToken();
    final response = await http
        .post(
          Uri.parse(url),
          headers: {
            'Content-Type': 'application/json',
            if (token != null) 'Authorization': 'Bearer $token',
          },
          body: jsonEncode({...data, 'op': op}),
        )
        .timeout(Duration(seconds: op == 'scan' ? 12 : 90));
    if (response.statusCode == 401) await auth.signOut();
    final result = jsonDecode(utf8.decode(response.bodyBytes)) as RowData;
    if (response.statusCode != 200) {
      throw Failure(
        result['error'] ?? 'Layanan belum tersedia.',
        uncertain: response.statusCode >= 500,
      );
    }
    return result;
  } on Failure {
    rethrow;
  } catch (_) {
    throw const Failure(
      'Hasil belum terkonfirmasi. Periksa jaringan dan coba lagi.',
      uncertain: true,
    );
  }
}

class School {
  School(this.id, this.info);
  final String id;
  RowData info;
  String get role => info['role'];
  String get today => info['today'];
  bool get admin => role == 'admin';
  bool get guardian => role == 'guardian';
  bool get officer => role == 'gate';
  List<RowData> get rooms => rows(info['rooms']);
  Future<RowData> call(String op, [RowData data = const {}]) =>
      api(op, {'school': id, ...data});
  Future<void> refresh() async {
    info = await call('home');
  }

  Future<List<RowData>> students() async {
    final all = <RowData>[];
    String? cursor;
    do {
      final page = await call('students', {'cursor': cursor});
      all.addAll(rows(page['items']));
      cursor = page['cursor'];
    } while (cursor != null);
    return all;
  }
}
