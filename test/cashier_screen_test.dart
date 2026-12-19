import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/features/auth/login_screen.dart';
import 'package:kasir_donat/features/cashier/cart_panel.dart';
import 'package:kasir_donat/features/cashier/cashier_screen.dart';
import 'package:kasir_donat/features/cashier/menu_groups.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_helpers.dart';

void main() {
  testWidgets('ketuk menambah 1, tekan lama mengetik jumlah', (tester) async {
    final app = await AppTester.start(tester, stock: {'Klasik Original': 10});
    await app.openCashier();
    expect(isEnabled(tester, pay(0)), isFalse);

    await app.tap(tile('Klasik Original'));
    await app.tap(tile('Klasik Original'));
    expect(inTile('Klasik Original', '2x'), findsOneWidget);
    expect(inTile('Klasik Original', 'Sisa 8'), findsOneWidget);
    expect(isEnabled(tester, pay(12000)), isTrue);

    await app.longPress(tile('Klasik Original'));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '2');
    await app.type(find.byType(TextField), '5x');
    await app.tapText('Simpan');
    expect(app.cart.pieces, 5);

    await app.longPress(tile('Klasik Original'));
    await app.type(find.byType(TextField), '0');
    await app.tapText('Simpan');
    expect(app.cart.isEmpty, isTrue);
    await app.close();
  });

  testWidgets('stok 0 mati total; stok habis di pesanan masih bisa dikurangi',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Klasik Original': 2});
    await app.openCashier();

    expect(inTile('Klasik Susu vanila', 'Habis'), findsOneWidget);
    expect(inkOf(tester, 'Klasik Susu vanila').onTap, isNull);
    expect(inkOf(tester, 'Klasik Susu vanila').onLongPress, isNull);

    await app.longPress(tile('Klasik Original'));
    await app.type(find.byType(TextField), '3');
    expect(find.text('Stok hanya cukup untuk 2.'), findsOneWidget);
    expect(isEnabled(tester, 'Simpan'), isFalse);
    await app.type(find.byType(TextField), '2');
    await app.tapText('Simpan');

    expect(inTile('Klasik Original', 'Semua di pesanan'), findsOneWidget);
    expect(inkOf(tester, 'Klasik Original').onTap, isNull);
    await app.longPress(tile('Klasik Original'));
    await app.type(find.byType(TextField), '1');
    await app.tapText('Simpan');
    expect(app.cart.pieces, 1);
    await app.close();
  });

  testWidgets('tab Bomboloni memuat Classic dan Premium', (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Bomboloni Premium Lotus': 1}, size: tablet);
    await app.openCashier();
    await app.openTab('Bomboloni');
    expect(find.text('Classic'), findsOneWidget);
    expect(find.text('Premium'), findsOneWidget);
    await app.tap(tile('Bomboloni Premium Lotus'));
    expect(app.cart.total, 12000);
    await app.close();
  });

  test('jenis tak dikenal masuk tab Lainnya', () {
    SingleWithFlavors single(String name) => SingleWithFlavors(
        Product(
          id: name,
          kind: 'single',
          name: name,
          price: 1,
          isActive: true,
          sortOrder: 0,
          createdAt: 0,
          updatedAt: 0,
        ),
        const []);
    final tabs = singlesTabsOf(
        [for (final n in ['Donat Klasik', 'Bomboloni Baru', 'Kopi']) single(n)]);
    expect(tabs.map((t) => '${t.label} ${t.singles.length}'),
        ['Klasik 1', 'Topping 0', 'Bomboloni 1', 'Lainnya 1']);
  });

  testWidgets('tablet: menu dan keranjang berdampingan', (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Klasik Original': 2}, size: tablet);
    await app.openCashier();
    expect(find.byType(CartPanel), findsOneWidget);
    expect(find.text('Lihat pesanan'), findsNothing);

    await app.tap(tile('Klasik Original'));
    await app.tap(find.byTooltip('Tambah Klasik Original'));
    expect(app.cart.pieces, 2);
    expect(tooltipEnabled(tester, 'Tambah Klasik Original'), isFalse);
    await app.tap(find.byTooltip('Kurangi Klasik Original'));
    expect(app.cart.pieces, 1);
    expect(tooltipEnabled(tester, 'Tambah Klasik Original'), isTrue);
    await app.close();
  });

  testWidgets('HP: keranjang dari bawah, bisa ditarik, catatan, kosongkan',
      (tester) async {
    final app =
        await AppTester.start(tester, stock: {'Klasik Original': 2});
    await app.openCashier();
    expect(find.byType(CartPanel), findsNothing);
    await app.tap(tile('Klasik Original'));

    await tester.fling(find.text('Lihat pesanan'), const Offset(0, -80), 800);
    await app.settle();
    expect(find.byType(CartPanel), findsOneWidget);

    await app.tapText('Tambah catatan');
    await app.type(find.byType(TextField), 'Dibungkus');
    await app.tapText('Simpan');
    expect(find.text('Catatan: Dibungkus'), findsOneWidget);

    await app.tapText('Kosongkan');
    await app.tapText('Batal');
    expect(app.cart.isEmpty, isFalse);
    await app.tapText('Kosongkan');
    await app.tap(find.widgetWithText(FilledButton, 'Kosongkan'));
    expect(app.cart.isEmpty, isTrue);

    await tester.tapAt(const Offset(180, 10));
    await app.settle();
    expect(find.byType(CartPanel), findsNothing);
    await app.close();
  });

  testWidgets('geser kiri menghapus baris tanpa error', (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Klasik Original': 2, 'Klasik Gula halus': 2}, size: tablet);
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    await app.tap(tile('Klasik Gula halus'));
    await tester.drag(
        find.byType(Dismissible).first, const Offset(-340, 0));
    await app.settle();
    expect(app.cart.lines.single.title, 'Klasik Gula halus');
    expect(find.byType(Dismissible), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.close();
  });

  testWidgets('paket: tambah aktif hanya bila pas, lalu ubah dan hapus',
      (tester) async {
    final app = await AppTester.start(tester, stock: {
      'Klasik Original': 2,
      'Klasik Gula halus': 5,
      'Topping Oreo': 3,
    }, size: const Size(1280, 1400));
    await app.openCashier();
    await app.openTab('Paket');
    await app.tapText('Paket Mix Donat');
    final save = 'Tambah ke pesanan · ${formatRupiah(40000)}';

    Future<void> add(String name) => app.tap(find.byTooltip('Tambah $name'));
    expect(find.text('0 dari 3'), findsNWidgets(2));
    expect(isEnabled(tester, save), isFalse);
    expect(tooltipEnabled(tester, 'Tambah Topping Keju'), isFalse);
    await add('Klasik Original');
    await add('Klasik Original');
    // Batas sisa stok.
    expect(tooltipEnabled(tester, 'Tambah Klasik Original'), isFalse);
    await add('Klasik Gula halus');
    // Batas isi paket.
    expect(find.text('3 dari 3'), findsOneWidget);
    expect(tooltipEnabled(tester, 'Tambah Klasik Gula halus'), isFalse);
    for (var i = 0; i < 3; i++) {
      expect(isEnabled(tester, save), isFalse);
      await add('Topping Oreo');
    }
    await app.tapText(save);
    expect(app.cart.total, 40000);
    expect(app.cart.pieces, 6);

    // Topping habis terpakai, jadi paketnya tidak bisa dipilih lagi.
    expect(find.textContaining('Stok kurang: Donat Topping sisa 0'),
        findsWidgets);
    await app.tap(find.descendant(
        of: find.byType(TabBarView), matching: find.text('Paket Mix Donat')));
    expect(find.text('Simpan perubahan'), findsNothing);
    expect(find.text(save), findsNothing);

    // Ubah: isi paket sendiri tidak ikut mengurangi sisa stok.
    final id = app.cart.lines.single.id;
    await app.tap(find.textContaining('Ketuk untuk ubah rasa'));
    await app.tap(find.byTooltip('Kurangi Klasik Original'));
    expect(isEnabled(tester, 'Simpan perubahan'), isFalse);
    await add('Klasik Gula halus');
    await app.tapText('Simpan perubahan');
    expect(app.cart.lines.single.id, id);
    expect(app.cart.flavorTotals[app.shop.flavors['Klasik Gula halus']!.id], 2);

    await app.tap(find.byTooltip('Hapus Paket Mix Donat'));
    expect(app.cart.isEmpty, isTrue);
    await app.close();
  });

  testWidgets('draf melebihi stok: bayar mati dan rasanya disebut',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Klasik Original': 3}, size: tablet);
    await app.openCashier();
    for (var i = 0; i < 3; i++) {
      await app.tap(tile('Klasik Original'));
    }
    await app.db(() => app.shop.produce({'Klasik Original': -1}));
    await app.settle();
    expect(isEnabled(tester, pay(18000)), isFalse);
    expect(find.textContaining('Klasik Original: 3 di pesanan, stok 2'),
        findsOneWidget);
    await app.tap(find.byTooltip('Kurangi Klasik Original'));
    expect(isEnabled(tester, pay(12000)), isTrue);
    await app.close();
  });

  testWidgets('terkunci saat di kasir: kembali ke login, pesanan tetap ada',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Klasik Original': 3});
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    await app.longPress(tile('Klasik Original'));
    app.container.read(sessionProvider.notifier).lock();
    await app.settle();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(CashierScreen), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);
    expect(app.cart.pieces, 1);
    expect(tester.takeException(), isNull);
    await app.close();
  });

  for (final size in [phone, const Size(640, 360), tablet]) {
    testWidgets('teks besar tanpa overflow di $size', (tester) async {
      final app = await AppTester.start(tester,
          stock: {
            'Klasik Original': 9,
            'Topping Chocomaltine': 9,
            'Bomboloni Classic Vanila': 9,
            'Bomboloni Premium Pistachio kunafa': 9,
          },
          size: size,
          textScale: 2);
      await app.db(() => app.shop.settings.saveCartDraft(app.shop.cart([
            app.shop.single('Klasik Original', 2),
            app.shop.bundle('Paket Topping + Bomboloni Premium', {
              'Topping Chocomaltine': 3,
              'Bomboloni Premium Pistachio kunafa': 3,
            }),
          ])));
      app.container.invalidate(cartProvider);
      await app.settle();
      await app.openCashier();
      for (final tab in ['Topping', 'Bomboloni', 'Paket']) {
        await app.openTab(tab);
      }
      if (size != tablet) await app.tapText('Lihat pesanan');
      expect(find.byType(CartPanel), findsOneWidget);
      await app.tap(find
          .descendant(
              of: find.byType(CartPanel), matching: find.text(pay(71000)))
          .first);
      expect(find.text('Pembayaran'), findsOneWidget);
      await app.tapText('Uang pas');
      await app.tapText('Selesai');
      expect(find.text('Transaksi baru'), findsOneWidget);
      await app.tapText('Transaksi baru');
      await app.tap(find.byTooltip('Stok hari ini'));
      await app.tapText('Koreksi');
      await app.close();
    });
  }
}
