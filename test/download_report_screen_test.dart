import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/app_exception.dart';
import 'package:kasir_donat/data/export/report_file_output.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/features/auth/login_screen.dart';
import 'package:kasir_donat/features/reports/daily_report_screen.dart';
import 'package:kasir_donat/features/reports/download_report_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'widget_helpers.dart';

/// Mencatat berkas, bukan menyimpannya.
class FakeOutput implements ReportFileOutput {
  final saved = <String>[];
  final shared = <String>[];
  bool cancel = false;
  Object? error;

  /// Bila diisi, menunggu seperti pemilih lokasi yang masih terbuka.
  Completer<void>? gate;

  Future<bool> _record(List<String> names, ReportFile file) async {
    names.add(file.name);
    await gate?.future;
    final error = this.error;
    if (error != null) throw error;
    return !cancel;
  }

  @override
  Future<bool> save(ReportFile file) => _record(saved, file);

  @override
  Future<bool> share(ReportFile file) => _record(shared, file);
}

void main() {
  const saveLabel = 'Simpan ke perangkat';
  const refused = 'Laporan hanya untuk owner.';
  final preparing = find.text('Menyiapkan laporan...');

  late FakeOutput output;
  setUp(() => output = FakeOutput());

  Future<AppTester> open(
    WidgetTester tester, {
    Size size = phone,
    double textScale = 1,
    int? now,
  }) async {
    final app = await AppTester.start(tester,
        asOwner: true,
        stock: {'Klasik Original': 5},
        size: size,
        textScale: textScale,
        arrange: (shop) async {
          await shop.sell([shop.single('Klasik Original', 1)]);
          if (now != null) shop.now = now;
        },
        overrides: [reportFileOutputProvider.overrideWithValue(output)]);
    await app.tapText('Laporan harian');
    await app.tapText('Unduh laporan');
    expect(find.byType(DownloadReportScreen), findsOneWidget);
    return app;
  }

  /// Indikator proses tidak pernah diam, jadi tidak bisa pumpAndSettle.
  Future<void> pumpUntil(
      WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 1000 && !done(); i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)));
      await tester.pump(const Duration(milliseconds: 5));
    }
    expect(done(), isTrue, reason: 'Proses tidak selesai.');
  }

  Future<void> press(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pump();
  }

  Future<void> export(AppTester app, String label) async {
    await press(app.tester, label);
    await pumpUntil(app.tester, () => preparing.evaluate().isEmpty);
    await app.settle();
  }

  for (final (preset, dates, name) in [
    ('Hari ini', '19 Des 2026', 'laporan_2026-12-19_2026-12-19'),
    (
      '7 hari terakhir',
      '13 Des 2026 sampai 19 Des 2026',
      'laporan_2026-12-13_2026-12-19'
    ),
    (
      'Bulan ini',
      '1 Des 2026 sampai 19 Des 2026',
      'laporan_2026-12-01_2026-12-19'
    ),
  ]) {
    testWidgets('$preset: Excel disimpan, PDF dibagikan', (tester) async {
      final app = await open(tester);
      await app.tapText(preset);
      expect(find.text(dates), findsOneWidget);
      expect(find.textContaining('Semua rincian'), findsOneWidget);
      await export(app, saveLabel);
      expect(output.saved, ['$name.xlsx']);
      expect(output.shared, isEmpty);
      expect(find.text('Laporan disimpan.'), findsOneWidget);

      await app.tapText('PDF');
      expect(find.textContaining('Ringkasan saja'), findsOneWidget);
      await export(app, 'Bagikan');
      expect(output.saved, hasLength(1));
      expect(output.shared, ['$name.pdf']);
      expect(find.text('Laporan dibagikan.'), findsOneWidget);
      // Pilihan tetap utuh.
      expect(find.text(dates), findsOneWidget);
      expect(await app.db(() => app.shop.audit('export_report')),
          hasLength(2));
      await app.close();
    });
  }

  testWidgets('rentang bebas lewat pemilih tanggal Indonesia',
      (tester) async {
    final app = await open(tester);
    await app.tapText('7 hari terakhir');
    await app.tapText('Pilih tanggal');
    expect(find.text('Pilih rentang'), findsOneWidget);
    // Batal tidak mengubah pilihan.
    await app.tap(find.byType(CloseButton));
    expect(find.text('13 Des 2026 sampai 19 Des 2026'), findsOneWidget);

    await app.tapText('Pilih tanggal');
    await tester.tap(find.text('3').hitTestable().last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('10').hitTestable().last);
    await tester.pumpAndSettle();
    await app.tapText('Pilih');
    expect(find.text('3 Des 2026 sampai 10 Des 2026'), findsOneWidget);
    await export(app, saveLabel);
    expect(output.saved, ['laporan_2026-12-03_2026-12-10.xlsx']);
    await app.close();
  });

  testWidgets('awal Januari 2026: pemilih tetap terbuka dari 7 hari terakhir',
      (tester) async {
    final app = await open(tester,
        now: DateTime.utc(2026, 1, 3, 5).millisecondsSinceEpoch);
    await app.tapText('7 hari terakhir');
    expect(find.text('28 Des 2025 sampai 3 Jan 2026'), findsOneWidget);
    await app.tapText('Pilih tanggal');
    await app.tapText('Pilih');
    expect(find.text('1 Jan 2026 sampai 3 Jan 2026'), findsOneWidget);
    await app.close();
  });

  testWidgets('lewat tengah malam: pilihan cepat ikut bergeser',
      (tester) async {
    final app = await open(tester);
    await app.tapText('7 hari terakhir');
    app.shop.now = wib(20, 0, 1);
    app.container.invalidate(businessDateProvider);
    await app.settle();
    expect(find.text('14 Des 2026 sampai 20 Des 2026'), findsOneWidget);
    await export(app, saveLabel);
    expect(output.saved, ['laporan_2026-12-14_2026-12-20.xlsx']);
    await app.close();
  });

  testWidgets('tombol mati selama proses dan ketuk ganda hanya sekali',
      (tester) async {
    final app = await open(tester);
    output.gate = Completer();
    await tester.ensureVisible(find.text(saveLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(saveLabel));
    await tester.tap(find.text(saveLabel));
    await tester.pump();
    expect(preparing, findsOneWidget);
    expect(isEnabled(tester, saveLabel), isFalse);
    expect(isEnabled(tester, 'Bagikan'), isFalse);
    expect(
        tester
            .widgetList<ChoiceChip>(find.byType(ChoiceChip))
            .every((chip) => chip.onSelected == null),
        isTrue);

    await pumpUntil(tester, () => output.saved.isNotEmpty);
    expect(preparing, findsOneWidget);
    output.gate!.complete();
    await pumpUntil(tester, () => preparing.evaluate().isEmpty);
    await app.settle();
    expect(output.saved, hasLength(1));
    expect(isEnabled(tester, saveLabel), isTrue);
    await app.close();
  });

  testWidgets('dibatalkan: tanpa pesan dan tidak tercatat', (tester) async {
    final app = await open(tester);
    output.cancel = true;
    for (final label in [saveLabel, 'Bagikan']) {
      await export(app, label);
      expect(find.byType(SnackBar), findsNothing);
      expect(isEnabled(tester, label), isTrue);
    }
    expect(output.saved, hasLength(1));
    expect(output.shared, hasLength(1));
    expect(await app.db(() => app.shop.audit('export_report')), isEmpty);
    await app.close();
  });

  testWidgets('gagal: pesan tampil, pilihan utuh, bisa dicoba lagi',
      (tester) async {
    final app = await open(tester);
    await app.tapText('Bulan ini');
    await app.tapText('PDF');
    output.error = const AppException('Berkas gagal disimpan.');
    await export(app, saveLabel);
    expect(find.text('Berkas gagal disimpan.'), findsOneWidget);
    expect(find.text('1 Des 2026 sampai 19 Des 2026'), findsOneWidget);

    output.error = null;
    await export(app, saveLabel);
    expect(find.text('Laporan disimpan.'), findsOneWidget);
    expect(output.saved, List.filled(2, 'laporan_2026-12-01_2026-12-19.pdf'));
    await app.close();
  });

  testWidgets('kasir: tanpa jalan masuk, dan ditolak bila layarnya terbuka',
      (tester) async {
    final app = await open(tester);
    app.container.read(sessionProvider.notifier).start(app.shop.sari);
    await app.settle();
    expect(find.text(refused), findsOneWidget);
    expect(find.text(saveLabel), findsNothing);
    expect(find.text('Bagikan'), findsNothing);

    await app.back();
    expect(find.byType(DailyReportScreen), findsOneWidget);
    expect(find.text('Unduh laporan'), findsNothing);
    await app.back();
    expect(find.text('Laporan harian'), findsNothing);
    await app.close();
  });

  testWidgets('terkunci di tengah proses: layar login tidak terganggu',
      (tester) async {
    final app = await open(tester);
    output.gate = Completer();
    await press(tester, saveLabel);
    await pumpUntil(tester, () => output.saved.isNotEmpty);

    // Selesai persis selagi layarnya sedang ditutup.
    app.container.read(sessionProvider.notifier).lock();
    await tester.pump();
    expect(find.text(refused), findsWidgets);
    expect(find.text(saveLabel), findsNothing);
    output.gate!.complete();
    await app.settle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(DownloadReportScreen), findsNothing);
    expect(find.byType(SnackBar), findsNothing);
    expect(tester.takeException(), isNull);
    // Berkasnya sudah keluar, jadi tetap tercatat.
    expect(await app.db(() => app.shop.audit('export_report')), hasLength(1));
    await app.close();
  });

  testWidgets('terkunci lama di tengah proses: hasilnya diabaikan',
      (tester) async {
    final app = await open(tester);
    output.gate = Completer();
    await press(tester, saveLabel);
    await pumpUntil(tester, () => output.saved.isNotEmpty);
    await app.lock();
    output.gate!.complete();
    await app.settle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.close();
  });

  for (final size in [phone, tablet]) {
    testWidgets('teks besar di $size', (tester) async {
      // Font bawaan tes jauh lebih lebar daripada huruf di perangkat.
      await (FontLoader('Roboto')
            ..addFont(rootBundle.load('assets/fonts/Roboto-Regular.ttf')))
          .load();
      // Januari: judul pemilih tanggal memuat tahun, jadi paling panjang.
      final app = await open(tester,
          size: size,
          textScale: 2,
          now: DateTime.utc(2027, 1, 3, 5).millisecondsSinceEpoch);
      await app.tapText('7 hari terakhir');
      expect(find.text('28 Des 2026 sampai 3 Jan 2027'), findsOneWidget);
      await app.tapText('Pilih tanggal');
      await app.tapText('Pilih');
      await app.tapText('7 hari terakhir');
      await app.tapText('PDF');
      output.gate = Completer();
      await press(tester, saveLabel);
      expect(preparing, findsOneWidget);
      await pumpUntil(tester, () => output.saved.isNotEmpty);
      output.gate!.complete();
      await pumpUntil(tester, () => preparing.evaluate().isEmpty);
      await app.settle();
      expect(find.text('Laporan disimpan.'), findsOneWidget);
      for (final target in [
        ...find.byType(ChoiceChip).evaluate(),
        ...find.byWidgetPredicate((w) => w is ButtonStyleButton).evaluate(),
      ]) {
        expect(target.size!.height, greaterThanOrEqualTo(48));
      }
      await app.close();
    });
  }
}
