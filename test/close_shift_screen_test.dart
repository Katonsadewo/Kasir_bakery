import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/app_exception.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/features/auth/login_screen.dart';
import 'package:kasir_donat/features/shifts/close_shift_screen.dart';
import 'package:kasir_donat/features/shifts/shift_closed_screen.dart';
import 'package:kasir_donat/features/shifts/shift_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_helpers.dart';

void main() {
  const stock = {'Donat': 10, 'Bomboloni': 5};
  final cashField = find.byType(TextField).first;

  Finder inputOf(String name) => find.descendant(
      of: find
          .ancestor(of: find.text(name), matching: find.byType(Row))
          .first,
      matching: find.byType(TextField));

  String textOf(WidgetTester tester, Finder field) =>
      tester.widget<TextField>(field).controller!.text;

  Future<Map<String, int?>> leftovers(AppTester app) => app.db(() async => {
        for (final row in await app.shop.db.select(app.shop.db.stockDays).get())
          if (row.leftoverQty != null) row.stockItemId: row.leftoverQty,
      });

  Future<void> confirmClose(AppTester app) =>
      app.tap(find.widgetWithText(FilledButton, 'Tutup shift'));

  testWidgets('wajib lengkap, 0 boleh, isian bertahan setelah hitung ulang',
      (tester) async {
    final app = await AppTester.start(tester, stock: stock);
    await app.tapText('Tutup shift');
    expect(textOf(tester, inputOf('Donat')), isEmpty);
    expect(find.byType(TextField), findsNWidgets(3));
    // Angka aplikasi tidak dibocorkan sebelum dihitung.
    expect(find.textContaining('10'), findsNothing);

    await app.type(cashField, '100000');
    expect(find.text('Sisa stok: 2 dari 2 belum diisi.'), findsOneWidget);
    await app.type(inputOf('Donat'), '0');
    expect(find.text('Sisa stok: 1 dari 2 belum diisi.'), findsOneWidget);
    expect(isEnabled(tester, 'Lanjut'), isFalse);
    await app.type(inputOf('Bomboloni'), '4');
    expect(find.textContaining('belum diisi'), findsNothing);

    await app.tapText('Lanjut');
    expect(find.text('Sisa Donat'), findsOneWidget);
    expect(find.text('0 pcs'), findsOneWidget);
    expect(find.text('Sisa Bomboloni'), findsOneWidget);
    expect(find.text('4 pcs'), findsOneWidget);
    await app.tapText('Hitung ulang');
    expect(textOf(tester, cashField), '100.000');
    expect(textOf(tester, inputOf('Donat')), '0');
    await app.type(inputOf('Bomboloni'), '5');
    await app.tapText('Lanjut');
    await confirmClose(app);

    expect(find.byType(CloseShiftScreen), findsNothing);
    expect(find.byType(ShiftClosedScreen), findsOneWidget);
    expect(find.text('Aplikasi 10 · Dihitung 0'), findsOneWidget);
    expect(find.text('Kurang 10'), findsOneWidget);
    expect(find.text('Aplikasi 5 · Dihitung 5'), findsOneWidget);
    expect(find.text('Pas'), findsNWidgets(2));
    expect(find.textContaining('Besok mulai dari angka ini'), findsOneWidget);
    await app.tapText('Selesai');
    expect(find.text('Belum ada shift'), findsOneWidget);
    expect(await leftovers(app),
        app.shop.counts({'Donat': 0, 'Bomboloni': 5}));
    await app.close();
  });

  testWidgets('tanpa stok: sisa tidak diminta', (tester) async {
    final app = await AppTester.start(tester);
    await app.tapText('Tutup shift');
    expect(find.text('Tidak ada stok yang perlu dihitung.'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await app.type(cashField, '100000');
    await app.tapText('Lanjut');
    expect(find.textContaining('pcs'), findsNothing);
    await confirmClose(app);
    await app.tapText('Selesai');
    expect(find.text('Belum ada shift'), findsOneWidget);
    await app.close();
  });

  testWidgets('ditolak karena ada produksi baru: isian tetap, stok muncul',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Donat': 10});
    await app.tapText('Tutup shift');
    await app.type(cashField, '100000');
    await app.type(inputOf('Donat'), '9');
    expect(find.text('Bomboloni'), findsNothing);
    await app.tapText('Lanjut');
    await app.db(() => app.shop.produce({'Bomboloni': 3}));
    await confirmClose(app);

    expect(find.text('Sisa Bomboloni belum diisi.'), findsOneWidget);
    expect(find.text('Sisa stok: 1 dari 2 belum diisi.'), findsOneWidget);
    expect(isEnabled(tester, 'Lanjut'), isFalse);
    expect(textOf(tester, inputOf('Donat')), '9');
    await app.type(inputOf('Bomboloni'), '3');
    await app.tapText('Lanjut');
    await confirmClose(app);
    await app.tapText('Selesai');
    expect(find.text('Belum ada shift'), findsOneWidget);
    await app.close();
  });

  testWidgets('stok induk dan menu lain: angka aplikasi baru tampil di akhir',
      (tester) async {
    final app = await AppTester.start(tester,
        size: tablet,
        stock: {'Donat': 37}, arrange: (shop) async {
      await shop.addSaltbread(stock: 23);
      await shop.sell([shop.single('Saltbread Original', 2)]);
    });
    // Donat 37, Saltbread 21, kas 100.000.
    void expectNoLeak() {
      for (final number in ['37', '23', '21', 'Aplikasi', 'seharusnya']) {
        expect(find.textContaining(number), findsNothing, reason: number);
      }
    }

    await app.tapText('Tutup shift');
    expect(find.byType(TextField), findsNWidgets(3));
    expect(find.text('Saltbread'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Donat')).dy,
        lessThan(tester.getTopLeft(find.text('Saltbread')).dy));
    expectNoLeak();
    await app.type(cashField, '95000');
    await app.type(inputOf('Donat'), '38');
    await app.type(inputOf('Saltbread Original'), '20');
    await app.tapText('Lanjut');
    expectNoLeak();
    await confirmClose(app);

    expect(find.text('Aplikasi 37 · Dihitung 38'), findsOneWidget);
    expect(find.text('Lebih 1'), findsOneWidget);
    expect(find.text('Aplikasi 21 · Dihitung 20'), findsOneWidget);
    expect(find.text('Kurang 1'), findsOneWidget);
    final cash = tester
        .widgetList<AmountRow>(find.byType(AmountRow))
        .singleWhere((r) => r.label == 'Selisih kas');
    expect(cash.value, startsWith('Kurang'));
    await app.tapText('Selesai');
    expect(
        await app.db(
            () async => (await app.shop.level('Saltbread Original')).available),
        20);
    await app.close();
  });

  testWidgets('terkunci di ringkasan: kembali ke beranda, shift tertutup',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Donat': 2});
    await app.tapText('Tutup shift');
    await app.type(cashField, '100000');
    await app.type(inputOf('Donat'), '2');
    await app.tapText('Lanjut');
    await confirmClose(app);
    expect(find.byType(ShiftClosedScreen), findsOneWidget);
    await app.switchTo(app.shop.sari);
    expect(find.byType(ShiftClosedScreen), findsNothing);
    expect(find.text('Belum ada shift'), findsOneWidget);
    await app.close();
  });

  testWidgets('daftar stok gagal dimuat: tidak bisa lanjut, bisa diulang',
      (tester) async {
    var fail = true;
    final app = await AppTester.start(tester, stock: stock, overrides: [
      stockItemsToCountProvider.overrideWith((ref, shiftId) {
        if (fail) throw const AppException('Gagal dibaca');
        return ref.watch(shiftRepositoryProvider).stockItemsToCount(shiftId);
      }),
    ]);
    await app.tapText('Tutup shift');
    await app.type(cashField, '100000');
    expect(find.text('Gagal dibaca'), findsOneWidget);
    expect(isEnabled(tester, 'Lanjut'), isFalse);
    fail = false;
    await app.tapText('Coba lagi');
    expect(textOf(tester, cashField), '100.000');
    expect(find.text('Sisa stok: 2 dari 2 belum diisi.'), findsOneWidget);
    await app.close();
  });

  testWidgets('keluar dengan isian terisi ditanya dulu', (tester) async {
    final app = await AppTester.start(tester, stock: stock);
    await app.tapText('Tutup shift');
    await app.type(inputOf('Bomboloni'), '4');
    await app.back();
    await app.tapText('Batal');
    expect(textOf(tester, inputOf('Bomboloni')), '4');
    await app.back();
    await app.tapText('Keluar');
    expect(find.byType(CloseShiftScreen), findsNothing);
    await app.close();
  });

  testWidgets('terkunci di konfirmasi: ke login, shift tetap terbuka',
      (tester) async {
    final app = await AppTester.start(tester, stock: stock);
    await app.tapText('Tutup shift');
    await app.type(cashField, '100000');
    await app.type(inputOf('Donat'), '9');
    await app.type(inputOf('Bomboloni'), '5');
    await app.tapText('Lanjut');
    await app.lock();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);

    // Terkunci tepat setelah konfirmasi ditekan.
    await app.switchTo(app.shop.sari);
    await app.tapText('Tutup shift');
    await app.type(cashField, '100000');
    await app.type(inputOf('Donat'), '9');
    await app.type(inputOf('Bomboloni'), '5');
    await app.tapText('Lanjut');
    await tester.tap(find.widgetWithText(FilledButton, 'Tutup shift'));
    await app.lock();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.close();
  });

  for (final size in [phone, tablet]) {
    testWidgets('teks besar dan keyboard di $size', (tester) async {
      final app =
          await AppTester.start(tester, stock: stock, size: size, textScale: 2);
      await app.tapText('Tutup shift');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await app.type(cashField, '100000');
      await app.type(inputOf('Donat'), '19');
      // Angkanya utuh, tidak tergulir di dalam kotaknya.
      expect(
          tester
              .state<ScrollableState>(find.descendant(
                  of: inputOf('Donat'), matching: find.byType(Scrollable)))
              .position
              .maxScrollExtent,
          0);
      await app.type(inputOf('Bomboloni'), '5');
      tester.view.viewInsets = FakeViewPadding.zero;
      await app.tapText('Lanjut');
      await confirmClose(app);
      expect(find.byType(ShiftClosedScreen), findsOneWidget);
      await app.tapText('Selesai');
      expect(find.text('Belum ada shift'), findsOneWidget);
      await app.close();
    });
  }
}
