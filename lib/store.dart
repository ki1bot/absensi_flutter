import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

typedef RowData = Map<String, dynamic>;
typedef Ref = DocumentReference<RowData>;
typedef Col = CollectionReference<RowData>;

const server = GetOptions(source: Source.server);
const wib = Duration(hours: 7);

String two(int n) => n.toString().padLeft(2, '0');

String dayKey(DateTime date) =>
    '${date.year}${two(date.month)}${two(date.day)}';

String dateLabel(DateTime d) => '${two(d.day)}-${two(d.month)}-${d.year}';

String minuteLabel(int m) => '${two(m ~/ 60)}:${two(m % 60)}';

String hour(Timestamp t) {
  final d = t.toDate().toUtc().add(wib);
  return '${two(d.hour)}:${two(d.minute)}:${two(d.second)}';
}

bool timely(Timestamp at, Timestamp cut) => at.compareTo(cut) < 0;

String status(RowData e) =>
    timely(e['at'], e['cut']) ? 'Tepat waktu' : 'Terlambat';

int minutes(String input) {
  if (!RegExp(r'^([01][0-9]|2[0-3]):[0-5][0-9]$').hasMatch(input)) {
    throw const FormatException('Gunakan jam 24 jam, misalnya 07:00.');
  }
  final parts = input.split(':').map(int.parse).toList();
  return parts.first * 60 + parts.last;
}

String label(String value) {
  final text = value.trim();
  if (text.isEmpty || text.length > 140) {
    throw const FormatException('Nama dan kelas harus berisi 1–140 karakter.');
  }
  return text;
}

String docId(String value) {
  if (value.isEmpty || value.contains('/') || value == '.' || value == '..') {
    throw const FormatException('ID dokumen tidak valid.');
  }
  return value;
}

class School {
  School(String id)
    : root = FirebaseFirestore.instance.collection('schools').doc(docId(id));

  final Ref root;

  FirebaseFirestore get db => root.firestore;
  String get uid => FirebaseAuth.instance.currentUser!.uid;
  Col get students => root.collection('students');
  Col get members => root.collection('members');
  Col get cards => root.collection('cards');

  Ref day(DateTime d) => root.collection('days').doc(dayKey(d));

  Col children(String u) => members.doc(docId(u)).collection('children');

  Future<void> create(String name, String operatorName, int time) async {
    if (root.id != uid) throw StateError('UID pendiri tidak sesuai.');

    await db.runTransaction((tx) async {
      if ((await tx.get(root)).exists) return;

      tx.set(root, {
        'name': label(name),
        'operator': label(operatorName),
        'owner': uid,
        'zone': 'Asia/Jakarta',
        'minutes': time,
      });

      tx.set(members.doc(uid), {
        'name': label(operatorName),
        'role': 'admin',
        'active': true,
      });
    });
  }

  Future<DateTime> today() async {
    final ref = root.collection('clocks').doc(uid);
    await db.runTransaction((tx) async {
      await tx.get(ref);
      tx.set(ref, {'at': FieldValue.serverTimestamp()});
    });
    final t = (await ref.get(server)).data()!['at'] as Timestamp;
    return t.toDate().toUtc().add(wib);
  }

  Future<List<QueryDocumentSnapshot<RowData>>> pages(
    Query<RowData> base,
  ) async {
    final result = <QueryDocumentSnapshot<RowData>>[];
    final sorted = base.orderBy(FieldPath.documentId);

    while (true) {
      final query = result.isEmpty
          ? sorted
          : sorted.startAfterDocument(result.last);
      final page = await query.limit(100).get(server);
      result.addAll(page.docs);
      if (page.size < 100) return result;
    }
  }

  Future<void> session(bool open) async {
    final date = await today();
    final ref = day(date);

    await db.runTransaction((tx) async {
      final school = (await tx.get(root)).data()!;
      final existing = await tx.get(ref);

      if (existing.exists) {
        tx.update(ref, {'open': open});
        return;
      }
      if (!open) throw StateError('Sesi belum dibuka.');

      final start = DateTime.utc(date.year, date.month, date.day).subtract(wib);
      final cut = start.add(Duration(minutes: (school['minutes'] as int) + 1));

      tx.set(ref, {
        'start': Timestamp.fromDate(start),
        'end': Timestamp.fromDate(start.add(const Duration(days: 1))),
        'cut': Timestamp.fromDate(cut),
        'open': true,
        'by': uid,
      });
    });
  }

  Future<void> grant(String u, String name, String role, String n) async {
    final ref = members.doc(docId(u));
    if (u == root.id) throw StateError('Admin pendiri bersifat tetap.');

    await db.runTransaction((tx) async {
      final old = (await tx.get(ref)).data();
      if (old != null && old['role'] != role) {
        throw StateError('UID telah memiliki peran berbeda.');
      }

      if (role == 'guardian') {
        final p = (await tx.get(students.doc(docId(n)))).data();
        if (p == null) throw StateError('NIS tidak ditemukan.');

        tx.set(children(u).doc(n), {'name': p['name'], 'group': p['group']});
      }

      tx.set(ref, {'role': role, 'name': label(name), 'active': true});
    });
  }

  Future<RowData> issue(String n, {bool replace = false}) async {
    final rnd = Random.secure();
    final fresh = List.generate(
      24,
      (_) => rnd.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    final ref = students.doc(n);

    return db.runTransaction((tx) async {
      final p = (await tx.get(ref)).data();
      if (p == null || p['active'] != true) {
        throw StateError('Siswa tidak aktif.');
      }

      final previous = p['token'] as String?;
      if (previous != null && !replace) return {...p, 'nis': n};

      if ((await tx.get(cards.doc(fresh))).exists) {
        throw StateError('Ulangi penerbitan.');
      }

      if (previous != null) tx.update(cards.doc(previous), {'active': false});

      tx.set(cards.doc(fresh), {'nis': n, 'active': true});
      tx.update(ref, {'token': fresh});

      return {...p, 'nis': n, 'token': fresh};
    });
  }

  Future<({bool first, Ref entry})> scan(
    String token,
    DateTime date,
    void Function(Ref) identified,
  ) async {
    if (!RegExp(r'^[0-9a-f]{48}$').hasMatch(token)) {
      throw StateError('Format kartu tidak dikenal.');
    }
    final session = day(date);

    return db.runTransaction((tx) async {
      final a = (await tx.get(session)).data();
      if (a == null || a['open'] != true) {
        throw StateError('Sesi tidak tersedia.');
      }

      final c = (await tx.get(cards.doc(token))).data();
      if (c == null || c['active'] != true) {
        throw StateError('Kartu asing atau sudah diganti.');
      }

      final n = c['nis'] as String;
      final p = (await tx.get(students.doc(n))).data();
      if (p == null || p['active'] != true || p['token'] != token) {
        throw StateError('Kartu atau siswa tidak aktif.');
      }

      final ref = session.collection('entries').doc(n);
      final old = await tx.get(ref);
      identified(ref);
      if (old.exists) return (first: false, entry: ref);

      tx.set(root.collection('scanReceipts').doc(uid), {
        'token': token,
        'at': FieldValue.serverTimestamp(),
      });

      tx.set(ref, {
        'nis': n,
        'name': p['name'],
        'group': p['group'],
        'cut': a['cut'],
        'by': uid,
        'at': FieldValue.serverTimestamp(),
      });

      return (first: true, entry: ref);
    });
  }
}
