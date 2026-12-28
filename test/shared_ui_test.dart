import 'package:absensi_flutter/attendance.dart';
import 'package:absensi_flutter/dashboard.dart';
import 'package:absensi_flutter/main.dart';
import 'package:absensi_flutter/store.dart';
import 'package:absensi_flutter/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'mobile_test.dart' show Fixture;

void main() {
  testWidgets('Judul dan aksi halaman tetap terlihat pada skala 200%', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(2)),
          child: child!,
        ),
        home: PageBody(
          'Verifikasi pembayaran',
          const [],
          actions: [
            IconButton(
              tooltip: 'Muat ulang',
              onPressed: () {},
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    final title = tester.getRect(find.text('Verifikasi pembayaran'));
    final action = find.byTooltip('Muat ulang');
    expect(title.right, lessThanOrEqualTo(tester.getRect(action).left));
    expect(action.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Daftar kosong menampilkan pesan sesuai fungsi halaman', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: Management(Fixture('super'), 'pending'),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Tidak ada pengajuan yang menunggu verifikasi.'),
      findsOneWidget,
    );
  });

  testWidgets('Kontrol kata sandi menjaga nilai pada layar kecil', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    var password = '';

    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 600),
            textScaler: TextScaler.linear(2),
          ),
          child: PageBody('Atur kata sandi', [
            field('Kata sandi', (value) => password = value, secret: true),
          ]),
        ),
      ),
    );

    final input = find.byType(EditableText);
    await tester.enterText(input, 'contoh-kata-sandi');
    expect(tester.widget<EditableText>(input).obscureText, isTrue);

    await tester.tap(find.byTooltip('Tampilkan kata sandi'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(input).obscureText, isFalse);
    expect(tester.widget<EditableText>(input).controller.text, password);

    await tester.tap(find.byTooltip('Sembunyikan kata sandi'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(input).obscureText, isTrue);
    expect(password, 'contoh-kata-sandi');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pilihan kosong dinonaktifkan dengan petunjuk', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: appTheme(),
        home: PageBody('Siswa', [
          select('Kelas', const {}, '', (_) => fail('Tidak ada pilihan')),
        ]),
      ),
    );

    final dropdown = find.byType(DropdownButton<String>);
    expect(tester.widget<DropdownButton<String>>(dropdown).onChanged, isNull);
    expect(find.text('Belum ada pilihan'), findsOneWidget);
  });

  testWidgets('Label, target sentuh, dan kontras pada layar inti', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await tester.binding.setSurfaceSize(const Size(360, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    try {
      for (final (label, screen) in [
        ('Masuk', const Account()),
        for (final role in roles.keys)
          (role, Home(Fixture(role), change: () {}, pushEnabled: false)),
        ('Sesi scanner tidak aktif', Gate(Fixture('gate'))),
      ]) {
        await tester.pumpWidget(MaterialApp(theme: appTheme(), home: screen));
        await tester.pumpAndSettle();
        for (final guideline in [
          labeledTapTargetGuideline,
          androidTapTargetGuideline,
          textContrastGuideline,
        ]) {
          await expectLater(tester, meetsGuideline(guideline), reason: label);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      }
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Tombol masuk dapat dijangkau saat ruang layar berkurang', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 260);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(
      MaterialApp(theme: appTheme(), home: const Account()),
    );
    final password = find.byType(TextFormField).at(1);
    await tester.ensureVisible(password);
    await tester.enterText(password, 'kata-sandi-uji');

    final submit = find.widgetWithText(FilledButton, 'Masuk');
    await tester.scrollUntilVisible(
      submit,
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(tester.element(submit), alignment: 0.5);
    await tester.pumpAndSettle();
    expect(submit.hitTestable(), findsOneWidget);
    expect(tester.getRect(submit).bottom, lessThanOrEqualTo(340));
  });

  testWidgets('Scanner menjelaskan kondisi sesi saat mode diganti', (
    tester,
  ) async {
    final school = Fixture('gate');
    school.info['session'] = {
      'academic': true,
      'open': false,
      'checkout': false,
    };
    await tester.pumpWidget(MaterialApp(theme: appTheme(), home: Gate(school)));
    await tester.pumpAndSettle();

    expect(find.text('Sesi masuk ditutup.'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Pulang'));
    await tester.pumpAndSettle();
    expect(find.text('Sesi pulang dimulai pukul 14:30.'), findsOneWidget);
  });
}
