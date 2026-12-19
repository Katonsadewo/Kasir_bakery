import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/features/auth/login_screen.dart';
import 'package:kasir_donat/features/home/home_screen.dart';
import 'package:kasir_donat/features/shifts/close_shift_screen.dart';
import 'package:kasir_donat/features/stock/stock_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_helpers.dart';

void main() {
  /// Isian stok induk [name].
  Finder inputOf(String name) => find.descendant(
      of: find
          .ancestor(of: find.text(name), matching: find.byType(Row))
          .first,
      matching: find.byType(TextField));

  testWidgets('stok: tambah produksi lalu koreksi', (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 3}, size: tablet);
    await app.tapText('Stok hari ini');
    expect(find.text('Simpan produksi'), findsNothing);
    expect(isEnabled(tester, 'Selesai'), isTrue);

    await app.type(inputOf('Bomboloni'), '12');
    // Stok berubah selagi mengisi: isian tetap ada.
    await app.db(() => app.shop.produce({'Donat': 1}));
    await app.settle();
    expect(find.text('Produksi 4 · Terjual 0 · Sisa 4'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);

    // Isian produksi tidak ikut pindah ke mode koreksi.
    await app.tapText('Koreksi');
    expect(find.text('12'), findsNothing);
    expect(isEnabled(tester, 'Simpan koreksi'), isFalse);
    await app.tapText('Tambah produksi');
    await app.tapText('Simpan produksi');
    expect(find.text('Produksi 12 · Terjual 0 · Sisa 12'), findsOneWidget);
    expect(isEnabled(tester, 'Selesai'), isTrue);

    await app.tapText('Koreksi');
    await app.type(inputOf('Bomboloni'), '13');
    await app.tapText('Simpan koreksi');
    expect(find.textContaining('terlalu besar'), findsOneWidget);
    expect(find.text('13'), findsOneWidget);
    await app.type(inputOf('Bomboloni'), '2');
    await app.tapText('Simpan koreksi');
    expect(find.text('Produksi 10 · Terjual 0 · Sisa 10'), findsOneWidget);
    await app.close();
  });

  testWidgets('stok: keluar dengan isian belum disimpan ditanya dulu',
      (tester) async {
    final app = await AppTester.start(tester);
    await app.tapText('Stok hari ini');
    await app.type(inputOf('Bomboloni'), '12');
    await tester.binding.handlePopRoute();
    await app.settle();
    await app.tapText('Batal');
    expect(find.text('12'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await app.settle();
    await app.tapText('Keluar');
    expect(find.byType(StockScreen), findsNothing);
    await app.close();
  });

  testWidgets('stok: tombol simpan tetap di atas keyboard', (tester) async {
    final app = await AppTester.start(tester);
    await app.tapText('Stok hari ini');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await app.type(inputOf('Bomboloni'), '12');
    expect(tester.getBottomLeft(find.text('Simpan produksi')).dy,
        lessThan(phone.height - 300));
    await app.tapText('Simpan produksi');
    expect(find.text('Produksi 12 · Terjual 0 · Sisa 12'), findsOneWidget);
    await app.close();
  });

  Future<void> openShift(AppTester app) async {
    await app.tapText('Buka shift');
    await app.type(find.byType(TextField), '100000');
    await app.tap(find.widgetWithText(FilledButton, 'Buka shift'));
  }

  testWidgets('buka shift dengan produksi kosong: layar stok muncul',
      (tester) async {
    final app = await AppTester.start(tester, openShift: false);
    expect(find.text('Mulai jualan'), findsNothing);
    await openShift(app);
    expect(find.byType(StockScreen), findsOneWidget);
    expect(find.textContaining('stok 0 tidak bisa dijual'), findsOneWidget);
    await app.type(inputOf('Donat'), '5');
    await app.tapText('Simpan produksi');
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Mulai jualan'), findsOneWidget);
    await app.close();
  });

  testWidgets('buka shift dengan produksi terisi: langsung ke beranda',
      (tester) async {
    final app = await AppTester.start(tester,
        openShift: false, stock: {'Donat': 1});
    await openShift(app);
    expect(find.byType(StockScreen), findsNothing);
    expect(find.text('Mulai jualan'), findsOneWidget);
    await app.close();
  });

  for (final stock in [
    const <String, int>{},
    const {'Donat': 1},
  ]) {
    testWidgets(
        'terkunci saat membuka shift, produksi '
        '${stock.isEmpty ? 'kosong' : 'terisi'}: layar login utuh',
        (tester) async {
      final app =
          await AppTester.start(tester, openShift: false, stock: stock);
      await app.tapText('Buka shift');
      await app.type(find.byType(TextField), '100000');
      await app.tapAndLock(find.widgetWithText(FilledButton, 'Buka shift'));
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(StockScreen), findsNothing);

      app.container.read(sessionProvider.notifier).start(app.shop.sari);
      await app.settle();
      expect(find.text('Mulai jualan'), findsOneWidget);
      await app.close();
    });
  }

  testWidgets('beranda pemilik shift dan penanda pesanan', (tester) async {
    final app = await AppTester.start(tester, stock: {'Donat': 1});
    expect(find.text('Stok hari ini'), findsOneWidget);
    expect(find.text('Laporan harian'), findsNothing);
    expect(find.text('Ada pesanan belum dibayar'), findsNothing);
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    await tester.binding.handlePopRoute();
    await app.settle();
    expect(find.text('Ada pesanan belum dibayar'), findsOneWidget);
    expect(find.text('1 pcs · ${formatRupiah(6000)}'), findsOneWidget);
    await app.close();
  });

  testWidgets('beranda owner: tanpa jualan di shift kasir',
      (tester) async {
    final app = await AppTester.start(tester, asOwner: true);
    expect(find.text('Mulai jualan'), findsNothing);
    expect(find.text('Tutup shift'), findsOneWidget);
    expect(find.text('Stok hari ini'), findsOneWidget);
    expect(find.text('Laporan harian'), findsOneWidget);
    await app.close();
  });

  testWidgets('owner menutup shift kasir setelah mengosongkan pesanan',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Donat': 2});
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    app.container.read(sessionProvider.notifier).lock();
    await app.settle();
    app.container.read(sessionProvider.notifier).start(app.shop.owner);
    await app.settle();

    await app.tapText('Tutup shift');
    expect(find.textContaining('(1 pcs, ${formatRupiah(6000)})'),
        findsOneWidget);
    expect(find.text('Lanjut'), findsNothing);
    expect(find.byType(TextField), findsNothing);

    await app.tapText('Kosongkan pesanan');
    await app.tapText('Kosongkan');
    await app.type(find.byType(TextField).first, '100000');
    expect(isEnabled(tester, 'Lanjut'), isFalse);
    await app.type(inputOf('Donat'), '2');
    await app.tapText('Lanjut');
    await app.tap(find.widgetWithText(FilledButton, 'Tutup shift'));
    expect(find.byType(CloseShiftScreen), findsNothing);
    expect(find.text('Belum ada shift'), findsOneWidget);
    await app.close();
  });

  /// Tombol Tersedia / Habis milik rasa pertama bernama [flavor].
  Finder mark(String flavor, String label) => find.descendant(
      of: find
          .ancestor(of: find.text(flavor), matching: find.byType(Wrap))
          .first,
      matching: find.text(label));

  bool isMarked(WidgetTester tester, String flavor) => tester
      .widget<SegmentedButton<bool>>(find.ancestor(
          of: mark(flavor, 'Habis'),
          matching: find.byType(SegmentedButton<bool>)))
      .selected
      .single;

  testWidgets('stok: dua isian, tanda habis tersimpan tanpa mengganggu isian',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 3}, size: const Size(1280, 4000));
    await app.tapText('Stok hari ini');
    expect(find.byType(TextField), findsNWidgets(2));
    await app.type(inputOf('Donat'), '12');
    expect(isMarked(tester, 'Oreo'), isFalse);

    // Ketuk ganda sebelum tersimpan hanya mencatat satu kali.
    await tester.tap(mark('Oreo', 'Habis'));
    await tester.tap(mark('Oreo', 'Habis'));
    await app.settle();
    expect(isMarked(tester, 'Oreo'), isTrue);
    expect(isMarked(tester, 'Keju'), isFalse);
    expect(await app.db(() => app.shop.audit('mark_sold_out')), hasLength(1));
    expect(find.text('12'), findsOneWidget);

    await app.tap(mark('Oreo', 'Tersedia'));
    expect(isMarked(tester, 'Oreo'), isFalse);
    await app.tapText('Simpan produksi');
    expect(find.text('Produksi 15 · Terjual 0 · Sisa 15'), findsOneWidget);
    await app.close();
  });

  testWidgets('stok: hanya mengubah tanda habis, lalu Selesai',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 3}, size: const Size(1280, 4000));
    await app.tapText('Stok hari ini');
    await app.tap(mark('Oreo', 'Habis'));
    expect(find.text('Tersimpan: Topping Oreo habis hari ini.'),
        findsOneWidget);
    expect(isEnabled(tester, 'Selesai'), isTrue);
    await app.tapText('Selesai');
    expect(find.byType(StockScreen), findsNothing);

    await app.tapText('Stok hari ini');
    expect(isMarked(tester, 'Oreo'), isTrue);
    await app.close();
  });

  testWidgets('stok: tanda gagal disimpan, pesannya tampil', (tester) async {
    final app = await AppTester.start(tester, size: const Size(1280, 4000));
    await app.tapText('Stok hari ini');
    await app.db(() => (app.shop.db.update(app.shop.db.users)
          ..where((t) => t.id.equals(app.shop.sari.id)))
        .write(const UsersCompanion(isActive: Value(false))));
    await app.tap(mark('Oreo', 'Habis'));
    expect(find.byType(SnackBar), findsOneWidget);
    expect(isMarked(tester, 'Oreo'), isFalse);
    await app.close();
  });

  for (final size in [phone, tablet]) {
    testWidgets('stok: teks besar dan target sentuh di $size', (tester) async {
      final app = await AppTester.start(tester,
          stock: {'Donat': 100, 'Bomboloni': 40}, size: size, textScale: 2);
      await app.tapText('Stok hari ini');
      await tester.scrollUntilVisible(find.text('Pistachio kunafa'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await app.tap(mark('Pistachio kunafa', 'Habis'));
      expect(isMarked(tester, 'Pistachio kunafa'), isTrue);
      expect(tester.getSize(find.byType(SegmentedButton<bool>).last).height,
          greaterThanOrEqualTo(48));
      await app.close();
    });
  }
}
