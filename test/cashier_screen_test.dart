import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/domain/cart.dart';
import 'package:kasir_donat/domain/flavor_shape.dart';
import 'package:kasir_donat/features/auth/login_screen.dart';
import 'package:kasir_donat/features/cashier/bundle_picker_screen.dart';
import 'package:kasir_donat/features/cashier/bundle_tab.dart';
import 'package:kasir_donat/features/cashier/cart_panel.dart';
import 'package:kasir_donat/features/cashier/cashier_screen.dart';
import 'package:kasir_donat/features/cashier/cashier_tabs.dart';
import 'package:kasir_donat/features/cashier/flavor_grid.dart';
import 'package:kasir_donat/features/cashier/payment_screen.dart';
import 'package:kasir_donat/features/cashier/receipt_screen.dart';
import 'package:kasir_donat/features/cashier/stock_bar.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_helpers.dart';

/// Nama dan harga di kotak rasa redup.
bool isDim(WidgetTester tester, String label) =>
    tester
        .widget<Opacity>(
            find.descendant(of: tile(label), matching: find.byType(Opacity)))
        .opacity <
    1;

void main() {
  testWidgets('ketuk menambah 1, tekan lama mengetik jumlah', (tester) async {
    final app = await AppTester.start(tester, stock: {'Donat': 10});
    await app.openCashier();
    expect(isEnabled(tester, pay(0)), isFalse);

    await app.tap(tile('Klasik Original'));
    await app.tap(tile('Klasik Original'));
    expect(inTile('Klasik Original', '2'), findsOneWidget);
    expect(stockCard('Donat', 8), findsOneWidget);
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

  testWidgets('stok induk 0 redup; yang di pesanan masih bisa dikurangi',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Donat': 2});
    await app.openCashier();

    await app.longPress(tile('Klasik Original'));
    await app.type(find.byType(TextField), '3');
    expect(find.text('Tidak bisa lebih dari 2.'), findsOneWidget);
    expect(isEnabled(tester, 'Simpan'), isFalse);
    await app.type(find.byType(TextField), '2');
    await app.tapText('Simpan');

    // Stok dipakai bersama, jadi rasa lain ikut tidak bisa ditambah.
    for (final name in ['Klasik Original', 'Klasik Susu vanila']) {
      expect(inTile(name, 'Semua sudah di pesanan'), findsOneWidget);
      expect(inkOf(tester, name).onTap, isNull);
      expect(isDim(tester, name), isTrue);
    }
    await app.longPress(tile('Klasik Original'));
    await app.type(find.byType(TextField), '1');
    await app.tapText('Simpan');
    expect(app.cart.pieces, 1);
    expect(isDim(tester, 'Klasik Susu vanila'), isFalse);

    await app.openTab('Bomboloni');
    expect(inTile('Bomboloni Classic Vanila', 'Stok habis'),
        findsOneWidget);
    expect(inkOf(tester, 'Bomboloni Classic Vanila').onTap, isNull);
    expect(isDim(tester, 'Bomboloni Classic Vanila'), isTrue);
    await app.close();
  });

  testWidgets('sisa di atas: semua tab, saat digulir, berkurang oleh pesanan',
      (tester) async {
    for (final size in [phone, tablet]) {
      final app = await AppTester.start(tester,
          stock: {'Donat': 10, 'Bomboloni': 10}, size: size);
      await app.openCashier();
      await app.tap(tile('Klasik Original'));
      for (final tab in ['Klasik', 'Topping', 'Bomboloni', 'Paket']) {
        await app.openTab(tab);
        expect(stockCard('Donat', 9).hitTestable(), findsOneWidget);
        expect(stockCard('Bomboloni', 10).hitTestable(), findsOneWidget);
        expect(
            find.descendant(
                of: find.byType(FlavorTile),
                matching: find.textContaining('sisa')),
            findsNothing);
        await tester.drag(find.byType(TabBarView), const Offset(0, -300));
        await app.settle();
        expect(stockCard('Donat', 9).hitTestable(), findsOneWidget);
      }
      await app.db(() => app.container.read(cartProvider.notifier).saveBundle(
          app.shop.products['Paket Klasik + Bomboloni Classic']!,
          BundleSelection(needs: {
            app.shop.products['Donat Klasik']!.id: 3,
            app.shop.products['Bomboloni Classic']!.id: 3,
          }, flavors: [
            app.shop.pick('Klasik Original', 3),
            app.shop.pick('Bomboloni Classic Vanila', 3),
          ])));
      await app.settle();
      expect(stockCard('Donat', 6), findsOneWidget);
      expect(stockCard('Bomboloni', 7), findsOneWidget);
      await app.close();
    }
  });

  testWidgets('ketuk cepat berkali-kali semuanya masuk', (tester) async {
    final app = await AppTester.start(tester, stock: {'Donat': 10});
    await app.openCashier();
    for (var i = 0; i < 6; i++) {
      await tester.tap(tile('Klasik Original'));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await app.settle();
    expect(app.cart.pieces, 6);
    expect(find.byType(AlertDialog), findsNothing);
    await app.close();
  });

  testWidgets('tekan lama menandai habis dan membatalkannya', (tester) async {
    final app = await AppTester.start(tester, stock: {'Donat': 10});
    await app.openCashier();

    await app.longPress(tile('Klasik Original'));
    await app.tapText('Tandai habis hari ini');
    expect(find.byType(AlertDialog), findsNothing);
    expect(inTile('Klasik Original', 'Habis hari ini'), findsOneWidget);
    expect(inkOf(tester, 'Klasik Original').onTap, isNull);
    expect(isDim(tester, 'Klasik Original'), isTrue);
    expect(isDim(tester, 'Klasik Gula halus'), isFalse);

    // Kotak redup: batal tidak mengubah apa pun.
    await app.longPress(tile('Klasik Original'));
    expect(find.text('Klasik Original tersedia lagi?'), findsOneWidget);
    await app.tapText('Batal');
    expect(inTile('Klasik Original', 'Habis hari ini'), findsOneWidget);
    await app.longPress(tile('Klasik Original'));
    await app.tapText('Tersedia lagi');
    expect(isDim(tester, 'Klasik Original'), isFalse);

    // Redup karena stok 0 pun bisa ditandai.
    await app.openTab('Bomboloni');
    await app.longPress(tile('Bomboloni Classic Vanila'));
    await app.tapText('Tandai habis hari ini');
    expect(inTile('Bomboloni Classic Vanila', 'Habis hari ini'),
        findsOneWidget);
    await app.close();
  });

  testWidgets('pembaca layar: kotak rasa punya aksi tanda habis',
      (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await AppTester.start(tester, stock: {'Donat': 10});
    await app.openCashier();
    final node = tester.getSemantics(find.descendant(
        of: tile('Klasik Original'), matching: find.byType(MergeSemantics)));
    final data = node.getSemanticsData();
    expect(data.label, contains('Original'));
    expect(data.flagsCollection.isButton, isTrue);
    const action = CustomSemanticsAction(label: 'Tandai habis hari ini');
    final id = CustomSemanticsAction.getIdentifier(action);
    expect(data.customSemanticsActionIds, contains(id));
    node.owner!
        .performAction(node.id, SemanticsAction.customAction, id);
    await app.settle();
    expect(find.text('Tandai Klasik Original habis?'), findsOneWidget);
    await app.close();
    semantics.dispose();
  });

  testWidgets('habis saat sudah di pesanan: bayar mati sampai dihapus',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 10}, size: tablet);
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    await app.tap(tile('Klasik Original'));
    await app.tap(tile('Klasik Gula halus'));
    await app.db(() => app.shop.markSoldOut('Klasik Original'));
    await app.settle();
    expect(isEnabled(tester, pay(18000)), isFalse);
    expect(find.textContaining('Klasik Original ditandai habis hari ini'),
        findsOneWidget);
    expect(tooltipEnabled(tester, 'Tambah Klasik Original'), isFalse);

    await app.tap(find.byTooltip('Kurangi Klasik Original'));
    expect(isEnabled(tester, pay(12000)), isFalse);
    await app.tap(find.byTooltip('Kurangi Klasik Original'));
    expect(isEnabled(tester, pay(6000)), isTrue);
    expect(find.textContaining('Belum bisa dibayar'), findsNothing);
    await app.close();
  });

  testWidgets('tab Bomboloni memuat Classic dan Premium', (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Bomboloni': 1}, size: tablet);
    await app.openCashier();
    await app.openTab('Bomboloni');
    expect(find.text('Bomboloni Classic'), findsOneWidget);
    expect(find.text('Bomboloni Premium'), findsOneWidget);
    await app.tap(tile('Bomboloni Premium Lotus'));
    expect(app.cart.total, 12000);
    await app.close();
  });

  List<String> tabsOf(WidgetTester tester) =>
      tester.widget<CashierTabs>(find.byType(CashierTabs)).labels;

  testWidgets('menu lain: tab sendiri, stok per rasa di kotaknya',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 5}, size: tablet, arrange: (shop) async {
      await shop.addSaltbread(stock: 2);
      await shop.menu.addFlavor(
          actor: shop.owner,
          subcategoryId: shop.products['Saltbread']!.id,
          name: 'Keju',
          price: 16000,
          color: 0xFFF2B93B);
      await shop.readMenu();
      await shop.produce({'Saltbread Keju': 4});
    });
    await app.openCashier();
    expect(tabsOf(tester),
        ['Klasik', 'Topping', 'Bomboloni', 'Saltbread', 'Paket']);
    // Rasa Donat tanpa angka: sisanya di bar atas.
    expect(
        find.descendant(
            of: tile('Klasik Original'),
            matching: find.textContaining('sisa')),
        findsNothing);
    await app.openTab('Saltbread');
    // Tab dan judul jenisnya; stoknya tidak ada di bar atas.
    expect(find.text('Saltbread'), findsNWidgets(2));
    expect(find.byType(StockCard), findsNWidgets(2));
    expect(inTile('Saltbread Original', '2 sisa'), findsOneWidget);

    await app.tap(tile('Saltbread Original'));
    expect(inTile('Saltbread Original', '1 sisa'), findsOneWidget);
    await app.tap(tile('Saltbread Original'));
    expect(inTile('Saltbread Original', 'Semua sudah di pesanan'),
        findsOneWidget);
    expect(inkOf(tester, 'Saltbread Original').onTap, isNull);
    expect(tooltipEnabled(tester, 'Tambah Saltbread Original'), isFalse);
    // Rasa lain dan stok induk tidak terpengaruh.
    expect(inTile('Saltbread Keju', '4 sisa'), findsOneWidget);
    expect(inkOf(tester, 'Saltbread Keju').onTap, isNotNull);
    expect(stockCard('Donat', 5), findsOneWidget);
    expect(isEnabled(tester, pay(30000)), isTrue);
    await app.close();
  });

  testWidgets('tab berubah saat layar terbuka: yang dilihat tetap',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 5, 'Bomboloni': 5}, size: tablet);
    await app.openCashier();
    await app.openTab('Bomboloni');
    final shop = app.shop;
    TabController controller() =>
        tester.widget<CashierTabs>(find.byType(CashierTabs)).controller;
    String? current() => tabsOf(tester)[controller().index];

    await app.change(() async {
      await shop.addSaltbread();
      await shop.menu.setSubcategoryActive(
          actor: shop.owner,
          subcategoryId: shop.products['Donat Klasik']!.id,
          active: false);
    });
    expect(tabsOf(tester), ['Topping', 'Bomboloni', 'Saltbread', 'Paket']);
    expect(current(), 'Bomboloni');
    expect(tile('Bomboloni Classic Vanila').hitTestable(), findsOneWidget);

    // Tab yang sedang dilihat hilang.
    Future<void> setCategory(String subcategory, bool active) async {
      await app.change(() => shop.menu.setCategoryActive(
          actor: shop.owner,
          categoryId: shop.products[subcategory]!.categoryId!,
          active: active));
    }

    await setCategory('Bomboloni Classic', false);
    expect(tabsOf(tester), ['Topping', 'Saltbread', 'Paket']);
    expect(current(), 'Topping');
    expect(tile('Topping Oreo').hitTestable(), findsOneWidget);

    await app.openTab('Paket');
    await setCategory('Saltbread', false);
    expect(current(), 'Paket');
    expect(find.text('Paket 3 Topping'), findsOneWidget);

    // Tanpa satu pun menu: keterangan, lalu pulih lagi.
    await setCategory('Donat Topping', false);
    expect(find.textContaining('Belum ada menu yang dijual'), findsOneWidget);
    expect(find.byType(CashierTabs), findsNothing);
    await setCategory('Saltbread', true);
    expect(tabsOf(tester), ['Saltbread', 'Paket']);
    await app.openTab('Paket');
    expect(find.text('Belum ada paket yang dijual.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.close();
  });

  testWidgets('harga satuan dan paket berubah: perbarui, lalu bisa dibayar',
      (tester) async {
    for (final size in [phone, tablet]) {
      final app = await AppTester.start(tester,
          stock: {'Donat': 10},
          size: size,
          arrange: (shop) => shop.settings.saveCartDraft(shop.cart([
                shop.single('Klasik Original', 2),
                shop.bundle('Paket 3 Topping', {'Topping Oreo': 3}),
              ])));
      await app.openCashier();
      expect(isEnabled(tester, pay(37000)), isTrue);
      final before = app.cart.flavorTotals;
      await app.change(() async {
        final shop = app.shop;
        await shop.setPrice('Klasik Original', 7000);
        await shop.menu.setBundlePrice(
            actor: shop.owner,
            bundleId: shop.products['Paket 3 Topping']!.id,
            price: 26000);
      });
      expect(isEnabled(tester, pay(37000)), isFalse);
      if (size == phone) await app.tapText('Cek pesanan dulu');
      expect(find.textContaining('Harga Klasik Original berubah'), findsOneWidget);
      expect(
          find.textContaining('Harga Paket 3 Topping berubah'), findsOneWidget);
      await app.tapText('Perbarui pesanan');
      expect(find.text('Perbarui pesanan'), findsNothing);
      expect(app.cart.total, 40000);
      expect(app.cart.flavorTotals, before);
      await app.tap(find
          .descendant(
              of: find.byType(CartPanel), matching: find.text(pay(40000)))
          .first);
      await app.tapText('Uang pas');
      await app.tapText('Selesai');
      expect(find.byType(ReceiptScreen), findsOneWidget);
      await app.close();
    }
  });

  testWidgets('harga berubah saat pembayaran terbuka: alasan dan jalan kembali',
      (tester) async {
    final app =
        await AppTester.start(tester, stock: {'Donat': 5}, size: tablet);
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    await app.tapText(pay(6000));
    await app.db(() => app.shop.setPrice('Klasik Original', 7000));
    await app.settle();
    await app.tapText('Uang pas');
    await app.tapText('Selesai');
    expect(find.textContaining('Harga Klasik Original berubah').hitTestable(),
        findsOneWidget);
    await app.tapText('Kembali ke pesanan');
    expect(find.byType(PaymentScreen), findsNothing);
    await app.tapText('Perbarui pesanan');
    expect(isEnabled(tester, pay(7000)), isTrue);
    await app.close();
  });

  testWidgets('ganti nama saat kasir terbuka: tab dan pesanan tetap',
      (tester) async {
    final app =
        await AppTester.start(tester, stock: {'Donat': 5}, size: tablet);
    await app.openCashier();
    await app.openTab('Topping');
    await app.tap(tile('Topping Oreo'));
    await app.change(() async {
      final AppTester(:shop) = app;
      await shop.menu.updateCategory(
          actor: shop.owner,
          categoryId: shop.products['Donat Topping']!.categoryId!,
          name: 'Donut',
          shape: FlavorShape.donut);
      await shop.menu.renameSubcategory(
          actor: shop.owner,
          subcategoryId: shop.products['Donat Topping']!.id,
          name: 'Glaze');
    });
    expect(tabsOf(tester), ['Klasik', 'Glaze', 'Bomboloni', 'Paket']);
    expect(stockCard('Donut', 4), findsOneWidget);
    expect(inTile('Glaze Oreo', '1').hitTestable(), findsOneWidget);
    // Ganti nama saja tidak menghalangi pembayaran.
    await app.tap(tile('Glaze Oreo'));
    expect(isEnabled(tester, pay(18000)), isTrue);
    await app.tapText(pay(18000));
    await app.tapText('Uang pas');
    await app.tapText('Selesai');
    expect(find.byType(ReceiptScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('rasa pindah: satuan diperbarui, isi paket diganti sendiri',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 9, 'Bomboloni': 9},
        size: const Size(1280, 1400),
        arrange: (shop) => shop.settings.saveCartDraft(shop.cart([
              shop.single('Topping Oreo', 1),
              shop.bundle(
                  'Paket 3 Topping', {'Topping Oreo': 1, 'Topping Lotus': 2}),
            ])));
    await app.openCashier();
    expect(isEnabled(tester, pay(34000)), isTrue);
    await app.change(
        () => app.shop.editFlavor('Topping Oreo', to: 'Bomboloni Classic'));
    expect(isEnabled(tester, pay(34000)), isFalse);
    expect(find.textContaining('sudah pindah ke'), findsOneWidget);
    await app.tapText('Perbarui pesanan');
    expect(find.text('Bomboloni Classic Oreo'), findsOneWidget);
    // Satuan dan isi paketnya sama-sama Oreo, yang kini memakai stok ini.
    expect(stockCard('Bomboloni', 7), findsOneWidget);
    // Yang tersisa hanya bisa diperbaiki di paketnya.
    expect(find.text('Perbarui pesanan'), findsNothing);
    expect(find.textContaining('Ganti rasanya'), findsOneWidget);
    expect(isEnabled(tester, pay(34000)), isFalse);

    await app.tap(find.textContaining('Ketuk untuk ubah rasa'));
    expect(find.text('2 dari 3'), findsOneWidget);
    expect(find.text('Oreo'), findsNothing);
    expect(isEnabled(tester, 'Pilih 1 lagi'), isFalse);
    // Isi paket tidak menyebut harga satuan, hanya harga paketnya di judul.
    expect(
        find.descendant(
            of: find.byType(BundlePickerScreen),
            matching: find.textContaining('Rp')),
        findsOneWidget);
    await app.tap(find.byTooltip('Tambah Topping Keju'));
    await app.tapText('Simpan perubahan');
    expect(isEnabled(tester, pay(34000)), isTrue);
    await app.close();
  });

  testWidgets('tablet: menu dan keranjang berdampingan', (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 2}, size: tablet);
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
        await AppTester.start(tester, stock: {'Donat': 2});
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
        stock: {'Donat': 4}, size: tablet);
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
    final app = await AppTester.start(tester,
        stock: {'Donat': 7}, size: const Size(1280, 1400));
    await app.db(() => app.shop.markSoldOut('Topping Keju'));
    await app.openCashier();
    await app.openTab('Paket');
    await app.tapText('Paket Mix Donat');
    final save = 'Tambah ke pesanan · ${formatRupiah(40000)}';

    Future<void> add(String name) => app.tap(find.byTooltip('Tambah $name'));
    expect(find.text('0 dari 3'), findsNWidgets(2));
    expect(isEnabled(tester, 'Pilih 6 lagi'), isFalse);
    expect(tooltipEnabled(tester, 'Tambah Topping Keju'), isFalse);
    expect(find.text('Habis hari ini'), findsOneWidget);
    await add('Klasik Original');
    await add('Klasik Original');
    await add('Klasik Gula halus');
    // Batas isi paket; sisa Donat dipakai bersama Klasik dan Topping.
    expect(find.text('Lengkap, 3 dari 3'), findsOneWidget);
    expect(find.text('Sisa stok Donat 4'), findsNWidgets(2));
    expect(tooltipEnabled(tester, 'Tambah Klasik Gula halus'), isFalse);
    for (var i = 0; i < 3; i++) {
      expect(isEnabled(tester, 'Pilih ${3 - i} lagi'), isFalse);
      await add('Topping Oreo');
    }
    await app.tapText(save);
    expect(app.cart.total, 40000);
    expect(app.cart.pieces, 6);

    // Donat tinggal 1, jadi paketnya tidak bisa dipilih lagi.
    expect(find.text('Stok Donat tinggal 1, perlu 6'), findsWidgets);
    await app.tap(find.descendant(
        of: find.byType(TabBarView), matching: find.text('Paket Mix Donat')));
    expect(find.text('Simpan perubahan'), findsNothing);
    expect(find.text(save), findsNothing);

    // Ubah: isi paket sendiri tidak ikut mengurangi sisa stok.
    final id = app.cart.lines.single.id;
    await app.tap(find.textContaining('Ketuk untuk ubah rasa'));
    expect(find.text('Sisa stok Donat 1'), findsNWidgets(2));
    await app.tap(find.byTooltip('Keluarkan Klasik Original').first);
    expect(isEnabled(tester, 'Pilih 1 lagi'), isFalse);
    await add('Klasik Gula halus');
    await app.tapText('Simpan perubahan');
    expect(app.cart.lines.single.id, id);
    expect(app.cart.flavorTotals[app.shop.flavors['Klasik Gula halus']!.id], 2);

    await app.tap(find.byTooltip('Hapus Paket Mix Donat'));
    expect(app.cart.isEmpty, isTrue);
    await app.close();
  });

  testWidgets('paket: sisa induk dibagi antar jenis di layar pilih rasa',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 6}, size: const Size(1280, 1400));
    await app.openCashier();
    await app.openTab('Paket');
    await app.tapText('Paket Mix Donat');
    await app.tap(find.byTooltip('Tambah Klasik Original'));
    // Stok turun selagi memilih: 2 tersisa, 1 sudah dipilih.
    await app.db(() => app.shop.produce({'Donat': -4}));
    await app.settle();
    await app.tap(find.byTooltip('Tambah Topping Oreo'));
    expect(find.text('Sisa stok Donat 0'), findsNWidgets(2));
    expect(tooltipEnabled(tester, 'Tambah Klasik Original'), isFalse);
    expect(tooltipEnabled(tester, 'Tambah Topping Oreo'), isFalse);
    await app.close();
  });

  testWidgets('paket mati bila semua rasa satu jenis habis', (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 20}, size: const Size(1280, 1400));
    await app.db(() async {
      for (final name in app.shop.flavors.keys) {
        if (name.startsWith('Klasik ')) await app.shop.markSoldOut(name);
      }
    });
    await app.openCashier();
    await app.openTab('Paket');
    final card = find.ancestor(
        of: find.text('Paket Mix Donat'), matching: find.byType(BundleCard));
    expect(
        find.descendant(
            of: card, matching: find.text('Semua rasa Donat Klasik habis')),
        findsOneWidget);
    await app.tap(card);
    expect(find.byType(BundlePickerScreen), findsNothing);
    await app.tapText('Paket 6 Topping');
    expect(find.byType(BundlePickerScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('paket di pesanan: rasa yang baru habis bisa diganti',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 10},
        size: const Size(1280, 1400),
        arrange: (shop) async {
          await shop.settings.saveCartDraft(shop.cart([
            shop.bundle(
                'Paket 3 Klasik', {'Klasik Original': 1, 'Klasik Gula halus': 2}),
          ]));
          await shop.markSoldOut('Klasik Original');
        });
    await app.openCashier();
    expect(isEnabled(tester, pay(16000)), isFalse);
    await app.tap(find.textContaining('Ketuk untuk ubah rasa'));
    expect(find.text('Habis hari ini'), findsOneWidget);
    await app.tap(find.byTooltip('Keluarkan Klasik Original'));
    expect(tooltipEnabled(tester, 'Tambah Klasik Original'), isFalse);
    await app.tap(find.byTooltip('Tambah Klasik Gula halus'));
    await app.tapText('Simpan perubahan');
    expect(isEnabled(tester, pay(16000)), isTrue);
    await app.close();
  });

  testWidgets('draf melebihi stok: bayar mati dan stoknya disebut',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 3}, size: tablet);
    await app.openCashier();
    for (var i = 0; i < 3; i++) {
      await app.tap(tile('Klasik Original'));
    }
    await app.db(() => app.shop.produce({'Donat': -1}));
    await app.settle();
    expect(isEnabled(tester, pay(18000)), isFalse);
    expect(find.textContaining('Stok Donat tinggal 2, pesanan ini butuh 3.'),
        findsOneWidget);
    await app.tap(find.byTooltip('Kurangi Klasik Original'));
    expect(isEnabled(tester, pay(12000)), isTrue);
    await app.close();
  });

  testWidgets('terkunci saat di kasir: kembali ke login, pesanan tetap ada',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Donat': 3});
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
          // Setelah draf di bawah, Donat habis dan Bomboloni tersisa.
          stock: {'Donat': 5, 'Bomboloni': 9},
          size: size,
          textScale: 2,
          arrange: (shop) => shop.addSaltbread(stock: 120));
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
      final first = find.byType(FlavorTile).first;
      await tester.ensureVisible(first);
      await tester.pumpAndSettle();
      // Di layar pendek bagian tengah kotak tertutup bar bawah.
      await tester.longPressAt(tester.getTopLeft(first) + const Offset(24, 24));
      await app.settle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await app.tapText('Batal');
      await app.db(() => app.shop.markSoldOut('Klasik Gula halus'));
      await app.settle();
      for (final tab in ['Topping', 'Bomboloni', 'Saltbread', 'Paket']) {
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
