import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/app_exception.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/features/auth/login_screen.dart';
import 'package:kasir_donat/features/shifts/close_shift_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_helpers.dart';

void main() {
  const stock = {'Klasik Original': 10, 'Topping Oreo': 5};
  final cashField = find.byType(TextField).first;

  Finder inputOf(String flavor) => find.descendant(
      of: find
          .ancestor(of: find.text(flavor), matching: find.byType(Row))
          .first,
      matching: find.byType(TextField));

  String textOf(WidgetTester tester, Finder field) =>
      tester.widget<TextField>(field).controller!.text;

  Future<Map<String, int?>> leftovers(AppTester app) => app.db(() async => {
        for (final row in await app.shop.db.select(app.shop.db.stockDays).get())
          if (row.leftoverQty != null) row.flavorId: row.leftoverQty,
      });

  Future<void> confirmClose(AppTester app) =>
      app.tap(find.widgetWithText(FilledButton, 'Tutup shift'));

  testWidgets('wajib lengkap, 0 boleh, isian bertahan setelah hitung ulang',
      (tester) async {
    final app = await AppTester.start(tester, stock: stock);
    await app.tapText('Tutup shift');
    expect(textOf(tester, inputOf('Klasik Original')), isEmpty);
    expect(find.text('Klasik Susu vanila'), findsNothing);
    // Angka aplikasi tidak dibocorkan sebelum dihitung.
    expect(find.textContaining('10'), findsNothing);

    await app.type(cashField, '100000');
    expect(find.text('Sisa donat: 2 dari 2 rasa belum diisi.'), findsOneWidget);
    await app.type(inputOf('Klasik Original'), '0');
    expect(find.text('Sisa donat: 1 dari 2 rasa belum diisi.'), findsOneWidget);
    expect(isEnabled(tester, 'Lanjut'), isFalse);
    await app.type(inputOf('Topping Oreo'), '4');
    expect(find.textContaining('belum diisi'), findsNothing);

    await app.tapText('Lanjut');
    expect(find.text('4 pcs'), findsOneWidget);
    await app.tapText('Hitung ulang');
    expect(textOf(tester, cashField), '100.000');
    expect(textOf(tester, inputOf('Klasik Original')), '0');
    await app.type(inputOf('Topping Oreo'), '5');
    await app.tapText('Lanjut');
    await confirmClose(app);

    expect(find.byType(CloseShiftScreen), findsNothing);
    expect(find.text('Belum ada shift'), findsOneWidget);
    expect(await leftovers(app),
        app.shop.counts({'Klasik Original': 0, 'Topping Oreo': 5}));
    await app.close();
  });

  testWidgets('tanpa produksi: sisa tidak diminta', (tester) async {
    final app = await AppTester.start(tester);
    await app.tapText('Tutup shift');
    expect(find.textContaining('Tidak ada produksi pada Sabtu, 19 Des 2026'),
        findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    await app.type(cashField, '100000');
    await app.tapText('Lanjut');
    expect(find.text('Sisa donat'), findsNothing);
    await confirmClose(app);
    expect(find.text('Belum ada shift'), findsOneWidget);
    await app.close();
  });

  testWidgets('ditolak karena ada produksi baru: isian tetap, rasa muncul',
      (tester) async {
    final app = await AppTester.start(tester, stock: stock);
    await app.tapText('Tutup shift');
    await app.type(cashField, '100000');
    await app.type(inputOf('Klasik Original'), '9');
    await app.type(inputOf('Topping Oreo'), '5');
    await app.tapText('Lanjut');
    await app.db(() => app.shop.produce({'Topping Keju': 3}));
    await confirmClose(app);

    expect(find.text('Sisa Topping Keju belum diisi.'), findsOneWidget);
    expect(find.text('Sisa donat: 1 dari 3 rasa belum diisi.'), findsOneWidget);
    expect(isEnabled(tester, 'Lanjut'), isFalse);
    expect(textOf(tester, inputOf('Klasik Original')), '9');
    await app.type(inputOf('Topping Keju'), '3');
    await app.tapText('Lanjut');
    await confirmClose(app);
    expect(find.text('Belum ada shift'), findsOneWidget);
    await app.close();
  });

  testWidgets('daftar rasa gagal dimuat: tidak bisa lanjut, bisa diulang',
      (tester) async {
    var fail = true;
    final app = await AppTester.start(tester, stock: stock, overrides: [
      flavorsToCountProvider.overrideWith((ref, shiftId) {
        if (fail) throw const AppException('Gagal dibaca');
        return ref.watch(shiftRepositoryProvider).flavorsToCount(shiftId);
      }),
    ]);
    await app.tapText('Tutup shift');
    await app.type(cashField, '100000');
    expect(find.text('Gagal dibaca'), findsOneWidget);
    expect(isEnabled(tester, 'Lanjut'), isFalse);
    fail = false;
    await app.tapText('Coba lagi');
    expect(textOf(tester, cashField), '100.000');
    expect(find.text('Sisa donat: 2 dari 2 rasa belum diisi.'), findsOneWidget);
    await app.close();
  });

  testWidgets('keluar dengan isian terisi ditanya dulu', (tester) async {
    final app = await AppTester.start(tester, stock: stock);
    await app.tapText('Tutup shift');
    await app.type(inputOf('Topping Oreo'), '4');
    await app.back();
    await app.tapText('Batal');
    expect(textOf(tester, inputOf('Topping Oreo')), '4');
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
    await app.type(inputOf('Klasik Original'), '9');
    await app.type(inputOf('Topping Oreo'), '5');
    await app.tapText('Lanjut');
    await app.lock();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);

    // Terkunci tepat setelah konfirmasi ditekan.
    await app.switchTo(app.shop.sari);
    await app.tapText('Tutup shift');
    await app.type(cashField, '100000');
    await app.type(inputOf('Klasik Original'), '9');
    await app.type(inputOf('Topping Oreo'), '5');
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
      await app.type(inputOf('Klasik Original'), '9');
      await app.type(inputOf('Topping Oreo'), '5');
      tester.view.viewInsets = FakeViewPadding.zero;
      await app.tapText('Lanjut');
      await confirmClose(app);
      expect(find.text('Belum ada shift'), findsOneWidget);
      await app.close();
    });
  }
}
