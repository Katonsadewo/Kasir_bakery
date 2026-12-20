import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/features/auth/login_screen.dart';
import 'package:kasir_donat/features/cashier/cashier_tabs.dart';
import 'package:kasir_donat/features/cashier/receipt_screen.dart';
import 'package:kasir_donat/features/home/home_screen.dart';
import 'package:kasir_donat/features/menu/add_menu_screen.dart';
import 'package:kasir_donat/features/menu/bundle_prices_tab.dart';
import 'package:kasir_donat/features/menu/flavor_form_screen.dart';
import 'package:kasir_donat/features/menu/menu_screen.dart';
import 'package:kasir_donat/features/menu/price_form_screens.dart';
import 'package:kasir_donat/features/menu/rename_screen.dart';
import 'package:kasir_donat/features/menu/singles_menu_tab.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'widget_helpers.dart';

/// Bagian satu sub kategori, misal "Donat Topping".
Finder section(String name) => find.byWidgetPredicate(
    (w) => w is SubcategorySection && w.single.fullName == name);

Finder bundleCard(String name) => find.byWidgetPredicate(
    (w) => w is BundlePriceCard && w.bundle.product.name == name);

Finder inside(Finder parent, String text) =>
    find.descendant(of: parent, matching: find.text(text));

/// Tombol aksi owner, misal action('Tambah rasa Donat Topping').
Finder action(String label) => find
    .byWidgetPredicate((w) => w is Text && w.semanticsLabel == label);

Finder field(String label) => find.widgetWithText(TextField, label);

String typed(WidgetTester tester, String label) =>
    tester
        .widget<EditableText>(find.descendant(
            of: field(label), matching: find.byType(EditableText)))
        .controller
        .text;

void main() {
  Future<AppTester> openMenu(WidgetTester tester,
      {bool asOwner = true,
      Size size = tablet,
      double textScale = 1,
      Map<String, int> stock = const {},
      Future<void> Function(TestShop shop)? arrange}) async {
    final app = await AppTester.start(tester,
        asOwner: asOwner,
        size: size,
        textScale: textScale,
        stock: stock,
        arrange: arrange);
    await app.tapText('Menu dan harga');
    expect(find.byType(MenuScreen), findsOneWidget);
    return app;
  }

  /// Menjadi kasir dan membuka layar kasir.
  Future<void> sellAsCashier(AppTester app) async {
    await app.switchTo(app.shop.sari);
    await app.openCashier();
  }

  /// Titik tiga: nama rasa, "kategori X", atau "sub kategori X".
  Future<void> moreMenu(AppTester app, String target, String item) async {
    await app.tap(find.byTooltip('Atur $target'));
    await app.tap(find.descendant(
        of: find.byWidgetPredicate((w) => w is PopupMenuItem),
        matching: find.text(item)));
  }

  testWidgets('kasir melihat semua menu tanpa tombol ubah', (tester) async {
    final app = await openMenu(tester, asOwner: false, arrange: (shop) async {
      await shop.addSaltbread();
      await shop.menu.setFlavorActive(
          actor: shop.owner,
          flavorId: shop.flavors['Topping Oreo']!.id,
          active: false);
    });
    // Tombol kembali di AppBar tidak termasuk.
    final buttons = find.descendant(
        of: find.byType(TabBarView),
        matching: find.byWidgetPredicate(
            (w) => w is ButtonStyleButton || w is PopupMenuButton));
    expect(buttons, findsNothing);
    expect(inside(section('Donat Topping'), 'Oreo'), findsOneWidget);
    expect(
        inside(section('Donat Topping'), 'Berhenti dijual'), findsOneWidget);
    expect(inside(section('Saltbread'), formatRupiah(15000)),
        findsOneWidget);

    await app.openTab('Paket');
    expect(find.byType(BundlePriceCard), findsNWidgets(12));
    expect(
        inside(bundleCard('Paket 3 Klasik'), 'Hemat ${formatRupiah(2000)}'),
        findsOneWidget);
    expect(buttons, findsNothing);

    // Owner di layar yang sama mendapat tombolnya.
    await app.switchTo(app.shop.owner);
    await app.tapText('Menu dan harga');
    expect(find.byTooltip('Atur sub kategori Donat Klasik'), findsOneWidget);
    await app.close();
  });

  testWidgets('Saltbread baru: redup, isi produksi, lalu terjual',
      (tester) async {
    final app = await openMenu(tester, size: phone);
    await app.tapText('Tambah menu lain');
    expect(find.textContaining('Tiap rasa punya stok sendiri'), findsOneWidget);
    expect(isEnabled(tester, 'Simpan'), isFalse);
    await app.type(field('Nama menu'), '  ');
    expect(isEnabled(tester, 'Simpan'), isFalse);
    await app.type(field('Nama menu'), 'Saltbread');
    await app.tapText('Simpan');

    // Langsung diarahkan menambah rasa; kalau dilewati, ada keterangannya.
    expect(find.text('Saltbread tersimpan'), findsOneWidget);
    await app.back();
    expect(
        inside(section('Saltbread'), 'Belum tampil di kasir: tambah rasa dulu'),
        findsOneWidget);
    await app.tap(action('Tambah rasa Saltbread'));
    expect(isEnabled(tester, 'Simpan'), isFalse);
    await app.type(field('Nama rasa'), 'Original');
    expect(find.text('Isi harganya dulu.'), findsOneWidget);
    expect(isEnabled(tester, 'Simpan'), isFalse);
    await app.type(field('Harga per pcs'), '0');
    expect(find.text('Harga harus lebih dari 0.'), findsOneWidget);
    expect(isEnabled(tester, 'Simpan'), isFalse);
    await app.type(field('Harga per pcs'), '15000');
    await app.tapText('Simpan');
    expect(inside(section('Saltbread'), 'Original'), findsOneWidget);
    expect(find.textContaining('Belum tampil'), findsNothing);

    expect(find.textContaining('Isi produksinya di Stok hari ini'),
        findsOneWidget);

    await sellAsCashier(app);
    expect(stockCard('Donat', 0), findsOneWidget);
    await app.openTab('Saltbread');
    expect(inTile('Saltbread Original', 'Stok habis'),
        findsOneWidget);
    expect(inkOf(tester, 'Saltbread Original').onTap, isNull);

    await app.tap(find.byTooltip('Stok hari ini'));
    final input = find.descendant(
        of: find
            .ancestor(
                of: find.text('Saltbread Original'), matching: find.byType(Row))
            .first,
        matching: find.byType(TextField));
    await app.reveal(find.text('Saltbread Original'));
    await app.type(input, '3');
    await app.tapText('Simpan produksi');
    await app.tapText('Selesai');
    expect(inTile('Saltbread Original', '3 sisa'), findsOneWidget);
    await app.tap(tile('Saltbread Original'));
    expect(inTile('Saltbread Original', '2 sisa'), findsOneWidget);
    await app.tapText(pay(15000));
    await app.tapText('Uang pas');
    await app.tapText('Selesai');
    expect(find.byType(ReceiptScreen), findsOneWidget);
    expect(find.text('1x Saltbread Original'), findsOneWidget);
    await app.close();
  });

  testWidgets('sub kategori Donat baru mendapat tab sendiri', (tester) async {
    final app = await openMenu(tester, stock: {'Donat': 3});
    await app.tap(action('Tambah sub kategori di Donat'));
    expect(find.textContaining('Memakai stok Donat'), findsOneWidget);
    await app.type(field('Nama sub kategori'), 'Isi');
    await app.tapText('Simpan');
    expect(find.text('Donat Isi tersimpan'), findsOneWidget);
    await app.type(field('Nama rasa'), 'Coklat');
    await app.type(field('Harga per pcs'), '8000');
    await app.tapText('Simpan');

    await sellAsCashier(app);
    await app.openTab('Isi');
    await app.tap(tile('Isi Coklat'));
    expect(stockCard('Donat', 2), findsOneWidget);
    expect(isEnabled(tester, pay(8000)), isTrue);
    await app.close();
  });

  testWidgets('tambah dan ubah rasa Topping, dengan warna', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await openMenu(tester, size: phone, stock: {'Donat': 3});
    await app.tap(action('Tambah rasa Donat Topping'));
    await app.type(field('Nama rasa'), 'Matcha');
    await app.type(field('Harga per pcs'), '9500');
    expect(find.text('Warna gambar: Karamel'), findsOneWidget);
    expect(find.text('Topping Matcha'), findsOneWidget);

    final green = find.bySemanticsLabel('Hijau');
    expect(tester.getSemantics(green).flagsCollection.isSelected,
        Tristate.isFalse);
    expect(tester.getSize(green).shortestSide, greaterThanOrEqualTo(48));
    await app.tap(green);
    expect(tester.getSemantics(green).flagsCollection.isSelected,
        Tristate.isTrue);
    expect(find.byIcon(Icons.check), findsOneWidget);
    expect(find.text('Warna gambar: Hijau'), findsOneWidget);
    await app.tapText('Simpan');
    expect(inside(section('Donat Topping'), 'Matcha'), findsOneWidget);

    await moreMenu(app, 'Topping Matcha', 'Ubah rasa');
    expect(typed(tester, 'Nama rasa'), 'Matcha');
    expect(find.text('Warna gambar: Hijau'), findsOneWidget);
    await app.type(field('Nama rasa'), 'Matcha susu');
    await app.tapText('Simpan');

    await sellAsCashier(app);
    await app.openTab('Topping');
    await app.tester.scrollUntilVisible(tile('Topping Matcha susu'), 100,
        scrollable: find
            .descendant(
                of: find.byType(CustomScrollView),
                matching: find.byType(Scrollable))
            .first);
    await app.tap(tile('Topping Matcha susu'));
    expect(app.cart.total, 9500);
    await app.close();
    semantics.dispose();
  });

  testWidgets('ubah harga satu rasa: rasa lain dan paket tetap',
      (tester) async {
    final app = await openMenu(tester, stock: {'Donat': 3});
    await moreMenu(app, 'Klasik Original', 'Ubah rasa');
    expect(find.text('Harga paket tidak ikut berubah.'), findsOneWidget);
    expect(typed(tester, 'Harga per pcs'), '6.000');
    for (final price in ['', '0']) {
      await app.type(field('Harga per pcs'), price);
      expect(isEnabled(tester, 'Simpan'), isFalse);
    }
    await app.type(field('Harga per pcs'), '7000');
    await app.tapText('Simpan');
    expect(inside(section('Donat Klasik'), formatRupiah(7000)), findsOneWidget);
    expect(
        inside(section('Donat Klasik'), formatRupiah(6000)), findsNWidgets(3));
    await app.openTab('Paket');
    expect(inside(bundleCard('Paket 3 Klasik'), formatRupiah(16000)),
        findsOneWidget);

    // Dua harga di satu sub kategori, dibayar dengan total yang benar.
    await sellAsCashier(app);
    expect(inTile('Klasik Original', formatRupiah(7000)), findsOneWidget);
    expect(inTile('Klasik Gula halus', formatRupiah(6000)), findsOneWidget);
    await app.tap(tile('Klasik Original'));
    await app.tap(tile('Klasik Gula halus'));
    await app.tapText(pay(13000));
    await app.tapText('Uang pas');
    await app.tapText('Selesai');
    expect(find.byType(ReceiptScreen), findsOneWidget);
    expect(find.text(formatRupiah(7000)), findsOneWidget);
    expect(find.text(formatRupiah(6000)), findsOneWidget);
    await app.close();
  });

  testWidgets('Semua harga: rentang, akibat, dan jumlah yang berubah',
      (tester) async {
    final app = await openMenu(tester, size: phone, arrange: (shop) async {
      await shop.setPrice('Klasik Original', 7000);
      await shop.menu.setFlavorActive(
          actor: shop.owner,
          flavorId: shop.flavors['Klasik Original']!.id,
          active: false);
      await shop.menu.addCategory(actor: shop.owner, name: 'Kopi');
    });
    await moreMenu(app, 'sub kategori Donat Klasik', 'Semua harga');
    expect(
        find.text('Harga sekarang ${formatRupiah(6000)} sampai '
            '${formatRupiah(7000)}'),
        findsOneWidget);
    expect(find.textContaining('semua 4 rasa, termasuk yang berhenti dijual'),
        findsOneWidget);
    expect(find.textContaining('akan diganti semua'), findsOneWidget);
    expect(find.textContaining('Harga paket tidak ikut berubah'),
        findsOneWidget);
    expect(typed(tester, 'Harga baru per pcs'), '');
    expect(isEnabled(tester, 'Simpan'), isFalse);
    await app.type(field('Harga baru per pcs'), '0');
    expect(isEnabled(tester, 'Simpan'), isFalse);
    await app.type(field('Harga baru per pcs'), '7000');
    await app.tapText('Simpan');
    expect(find.textContaining('Harga 3 rasa menjadi'), findsOneWidget);
    expect(
        inside(section('Donat Klasik'), formatRupiah(7000)), findsNWidgets(4));

    await moreMenu(app, 'sub kategori Donat Klasik', 'Semua harga');
    expect(typed(tester, 'Harga baru per pcs'), '7.000');
    expect(find.textContaining('akan diganti semua'), findsNothing);
    await app.back();

    // Belum ada rasa: tidak ada harga yang bisa diisi.
    await app.tap(find.byTooltip('Atur sub kategori Kopi'));
    await tester.tap(find.text('Semua harga'), warnIfMissed: false);
    await app.settle();
    expect(find.byType(AllPricesScreen), findsNothing);
    await app.close();
  });

  testWidgets('pindah Topping ke Bomboloni: diberi tahu, lalu pindah tab',
      (tester) async {
    final app = await openMenu(tester, stock: {'Bomboloni': 3});
    await moreMenu(app, 'Topping Oreo', 'Ubah rasa');
    expect(find.textContaining('Pindah dari'), findsNothing);
    await app.tapText('Sub kategori: Donat Topping');
    expect(find.text('Kategori Bomboloni'), findsOneWidget);
    await app.tap(
        inside(find.byType(AlertDialog), 'Classic'));
    expect(find.text('Pindah dari Donat Topping ke Bomboloni Classic'),
        findsOneWidget);
    expect(
        find.textContaining('memakai stok Bomboloni. '
            'Penjualan lama tetap di stok Donat.'),
        findsOneWidget);
    expect(find.textContaining('tetap memakai nama lama'), findsOneWidget);
    expect(find.textContaining('rasa terakhir'), findsNothing);
    expect(find.text('Bomboloni Classic Oreo'), findsOneWidget);
    await app.tapText('Simpan');
    expect(inside(section('Bomboloni Classic'), 'Oreo'), findsOneWidget);
    expect(inside(section('Donat Topping'), 'Oreo'), findsNothing);

    await sellAsCashier(app);
    await app.openTab('Topping');
    expect(tile('Topping Lotus'), findsOneWidget);
    expect(find.text('Oreo'), findsNothing);
    await app.openTab('Bomboloni');
    await app.tap(tile('Bomboloni Classic Oreo'));
    expect(app.cart.total, 9000);
    expect(stockCard('Bomboloni', 2), findsOneWidget);
    await app.close();
  });

  testWidgets('pindah rasa terakhir menyebut paket; tujuan berhenti dijual',
      (tester) async {
    final app = await openMenu(tester, size: phone, arrange: (shop) async {
      for (final name in ['Vanila', 'Coklat']) {
        await shop.menu.setFlavorActive(
            actor: shop.owner,
            flavorId: shop.flavors['Bomboloni Classic $name']!.id,
            active: false);
      }
      await shop.menu.setSubcategoryActive(
          actor: shop.owner,
          subcategoryId: shop.products['Donat Topping']!.id,
          active: false);
    });
    await moreMenu(app, 'Bomboloni Classic Strawberry', 'Ubah rasa');
    await app.tapText('Sub kategori: Bomboloni Classic');
    await app.tap(inside(find.byType(AlertDialog), 'Topping'));
    // Dua paket lain sudah tidak tampil karena Topping berhenti dijual.
    expect(
        find.textContaining('Ini rasa terakhir di Bomboloni Classic, jadi '
            'Paket 3 Bomboloni Classic, Paket Mix Bomboloni, '
            'Paket Klasik + Bomboloni Classic tidak tampil lagi'),
        findsOneWidget);
    expect(find.textContaining('Donat Topping sedang berhenti dijual'),
        findsOneWidget);
    await app.close();
  });

  testWidgets('pindah ke nama yang sudah ada: ditolak dan isian utuh',
      (tester) async {
    final app = await openMenu(tester, size: phone);
    await moreMenu(app, 'Topping Lotus', 'Ubah rasa');
    await app.type(field('Harga per pcs'), '9500');
    await app.tapText('Sub kategori: Donat Topping');
    await app.tap(inside(find.byType(AlertDialog), 'Premium'));
    await app.tapText('Simpan');
    expect(find.textContaining('"Lotus" sudah dipakai'), findsOneWidget);
    expect(typed(tester, 'Nama rasa'), 'Lotus');
    expect(typed(tester, 'Harga per pcs'), '9.500');
    expect(find.text('Sub kategori: Bomboloni Premium'), findsOneWidget);
    await app.type(field('Nama rasa'), 'Lotus renyah');
    await app.tapText('Simpan');
    expect(inside(section('Bomboloni Premium'), 'Lotus renyah'),
        findsOneWidget);
    await app.close();
  });

  testWidgets('ganti nama kategori dan sub kategori: kasir dan paket jalan',
      (tester) async {
    final app = await openMenu(tester, stock: {'Donat': 5});
    await moreMenu(app, 'kategori Donat', 'Edit kategori');
    expect(typed(tester, 'Nama kategori'), 'Donat');
    expect(find.textContaining('Nama stoknya ikut berubah'), findsOneWidget);
    expect(find.textContaining('Nama paket tidak ikut berubah'),
        findsOneWidget);
    expect(find.textContaining('Struk dan laporan lama'), findsOneWidget);
    expect(find.textContaining('keduanya'), findsNothing);
    await app.type(field('Nama kategori'), ' ');
    expect(isEnabled(tester, 'Simpan'), isFalse);
    // Nama kembar: galat, isian utuh.
    await app.type(field('Nama kategori'), 'bomboloni');
    await app.tapText('Simpan');
    expect(find.textContaining('sudah dipakai'), findsOneWidget);
    expect(typed(tester, 'Nama kategori'), 'bomboloni');
    await app.type(field('Nama kategori'), 'Donut');
    await app.tapText('Simpan');
    await moreMenu(app, 'sub kategori Donut Topping', 'Ubah nama');
    await app.type(field('Nama sub kategori'), 'Klasik');
    await app.tapText('Simpan');
    expect(find.textContaining('sudah dipakai'), findsOneWidget);
    await app.type(field('Nama sub kategori'), 'Glaze');
    await app.tapText('Simpan');
    expect(section('Donut Glaze'), findsOneWidget);

    await sellAsCashier(app);
    expect(stockCard('Donut', 5), findsOneWidget);
    await app.openTab('Glaze');
    await app.tap(tile('Glaze Oreo'));
    expect(stockCard('Donut', 4), findsOneWidget);
    await app.openTab('Paket');
    await app.tapText('Paket 3 Topping');
    expect(find.text('Donut Glaze'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await app.tap(find.byTooltip('Tambah Glaze Oreo'));
    }
    await app.tapText('Tambah ke pesanan · ${formatRupiah(25000)}');
    expect(isEnabled(tester, pay(34000)), isTrue);
    await app.close();
  });

  testWidgets('menu lain: nama kategori dan sub kategori berganti bersama',
      (tester) async {
    for (final (target, action) in [
      ('kategori Saltbread', 'Edit kategori'),
      ('sub kategori Saltbread', 'Ubah nama'),
    ]) {
      final app = await openMenu(tester, arrange: (shop) => shop.addSaltbread());
      await moreMenu(app, target, action);
      expect(find.textContaining('keduanya ikut berubah'), findsOneWidget);
      await app.type(
          find.byType(TextField), 'Roti asin');
      await app.tapText('Simpan');
      expect(find.byTooltip('Atur kategori Roti asin'), findsOneWidget);
      expect(find.byTooltip('Atur sub kategori Roti asin'), findsOneWidget);
      await sellAsCashier(app);
      await app.openTab('Roti asin');
      expect(tile('Roti asin Original'), findsOneWidget);
      await app.close();
    }
  });

  testWidgets('berhenti jual dan jual lagi: rasa', (tester) async {
    final app = await openMenu(tester, stock: {'Donat': 3});
    await moreMenu(app, 'Topping Oreo', 'Berhenti jual');
    expect(find.text('Berhenti jual Topping Oreo?'), findsOneWidget);
    await app.tapText('Batal');
    expect(find.text('Berhenti dijual'), findsNothing);
    await moreMenu(app, 'Topping Oreo', 'Berhenti jual');
    await app.tap(find.widgetWithText(FilledButton, 'Berhenti jual'));
    expect(
        inside(section('Donat Topping'), 'Berhenti dijual'), findsOneWidget);

    await sellAsCashier(app);
    await app.openTab('Topping');
    expect(tile('Topping Lotus'), findsOneWidget);
    expect(tile('Topping Oreo'), findsNothing);

    await app.switchTo(app.shop.owner);
    await app.tapText('Menu dan harga');
    await moreMenu(app, 'Topping Oreo', 'Jual lagi');
    expect(find.text('Berhenti dijual'), findsNothing);
    await sellAsCashier(app);
    await app.openTab('Topping');
    expect(tile('Topping Oreo'), findsOneWidget);
    await app.close();
  });

  testWidgets('berhenti jual rasa terakhir menyebut paketnya', (tester) async {
    final app = await openMenu(tester, arrange: (shop) async {
      for (final name in ['Vanila', 'Coklat']) {
        await shop.menu.setFlavorActive(
            actor: shop.owner,
            flavorId: shop.flavors['Bomboloni Classic $name']!.id,
            active: false);
      }
    });
    await moreMenu(app, 'Bomboloni Classic Strawberry', 'Berhenti jual');
    expect(find.textContaining('Ini rasa terakhir'), findsOneWidget);
    expect(find.textContaining('4 paket yang memakainya'), findsOneWidget);
    await app.tap(find.widgetWithText(FilledButton, 'Berhenti jual'));
    expect(
        inside(section('Bomboloni Classic'),
            'Tidak tampil di kasir: semua rasanya berhenti dijual'),
        findsOneWidget);
    await app.openTab('Paket');
    expect(
        inside(bundleCard('Paket Mix Bomboloni'),
            'Tidak tampil di kasir: Bomboloni Classic tidak dijual'),
        findsOneWidget);
    await app.close();
  });

  for (final (level, name, tab, hidden) in [
    ('sub kategori', 'Donat Topping', 'Topping', ['Topping']),
    ('kategori', 'Donat', 'Klasik', ['Klasik', 'Topping']),
  ]) {
    testWidgets('berhenti jual dan jual lagi: $level', (tester) async {
      final app =
          await openMenu(tester, stock: {'Donat': 9, 'Bomboloni': 9});
      Finder tabText(String label) => find.descendant(
          of: find.byType(CashierTabs), matching: find.text(label));

      await moreMenu(app, '$level $name', 'Berhenti jual');
      expect(find.textContaining('paket yang memakainya juga tidak tampil'),
          findsOneWidget);
      await app.tap(find.widgetWithText(FilledButton, 'Berhenti jual'));
      expect(find.textContaining('Berhenti dijual. Semua'), findsOneWidget);
      if (level == 'kategori') {
        expect(
            inside(section('Donat Klasik'),
                'Tidak dijual karena kategori Donat berhenti dijual'),
            findsOneWidget);
      }

      await sellAsCashier(app);
      for (final label in hidden) {
        expect(tabText(label), findsNothing);
      }
      await app.openTab('Paket');
      expect(find.text('Paket Mix Donat'), findsNothing);
      expect(find.text('Paket Mix Bomboloni'), findsOneWidget);

      await app.switchTo(app.shop.owner);
      await app.tapText('Menu dan harga');
      await moreMenu(app, '$level $name', 'Jual lagi');
      await sellAsCashier(app);
      expect(tabText(tab), findsOneWidget);
      await app.openTab('Paket');
      expect(find.text('Paket Mix Donat'), findsOneWidget);
      await app.close();
    });
  }

  testWidgets('nama kembar: galat tampil, isian utuh, dan bisa diperbaiki',
      (tester) async {
    final app = await openMenu(tester, size: phone);
    await app.tapText('Tambah menu lain');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await app.type(field('Nama menu'), 'topping');
    // Tombol simpan dan galatnya terlihat di atas keyboard.
    expect(tester.getBottomLeft(find.text('Simpan')).dy,
        lessThan(phone.height - 300));
    await tester.tap(find.text('Simpan'));
    await app.settle();
    final error = find.textContaining('"topping" sudah dipakai');
    expect(tester.getBottomLeft(error).dy, lessThan(phone.height - 300));
    expect(typed(tester, 'Nama menu'), 'topping');
    await app.type(field('Nama menu'), 'Cheese Cake');
    await app.tapText('Simpan');
    expect(find.text('Cheese Cake tersimpan'), findsOneWidget);
    await app.back();

    await app.tap(action('Tambah rasa Donat Topping'));
    await app.type(field('Harga per pcs'), '9000');
    await app.type(field('Nama rasa'), 'OREO');
    await app.tapText('Simpan');
    expect(find.textContaining('"OREO" sudah dipakai'), findsOneWidget);
    expect(find.byType(FlavorFormScreen), findsOneWidget);
    expect(typed(tester, 'Nama rasa'), 'OREO');
    expect(typed(tester, 'Harga per pcs'), '9.000');
    await app.close();
  });

  testWidgets('ketuk ganda Simpan hanya menyimpan sekali', (tester) async {
    final app = await openMenu(tester);
    await app.tap(action('Tambah rasa Donat Topping'));
    await app.type(field('Nama rasa'), 'Matcha');
    await app.type(field('Harga per pcs'), '9000');
    await tester.tap(find.text('Simpan'));
    await tester.tap(find.text('Simpan'), warnIfMissed: false);
    await app.settle();
    expect(find.byType(MenuScreen), findsOneWidget);
    expect(find.textContaining('sudah dipakai'), findsNothing);
    expect(await app.db(() => app.shop.audit('add_flavor')), hasLength(1));
    await app.close();
  });

  testWidgets('harga paket: hemat, sama, dan lebih mahal saat mengetik',
      (tester) async {
    final app = await openMenu(tester, size: phone);
    await app.openTab('Paket');
    await app.tap(action('Ubah harga Paket 3 Klasik'));
    expect(
        find.text('Beli satuan ${formatRupiah(18000)}'), findsOneWidget);
    final input = field('Harga paket baru');
    Future<void> type(String price) => app.type(input, price);

    await type('15000');
    expect(find.text('Hemat ${formatRupiah(3000)}'), findsOneWidget);
    await type('18000');
    expect(find.text('Sama dengan beli satuan'), findsOneWidget);
    for (final price in ['', '0']) {
      await type(price);
      expect(isEnabled(tester, 'Simpan'), isFalse);
      expect(find.textContaining('Hemat'), findsNothing);
    }
    await type('20000');
    final warning = 'Lebih mahal ${formatRupiah(2000)}';
    expect(find.text(warning), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber), findsOneWidget);
    await app.tapText('Simpan');
    expect(inside(bundleCard('Paket 3 Klasik'), formatRupiah(20000)),
        findsOneWidget);
    expect(inside(bundleCard('Paket 3 Klasik'), warning), findsOneWidget);
    expect(find.textContaining('1 paket lebih mahal daripada beli satuan'),
        findsOneWidget);
    await app.close();
  });

  testWidgets('paket: rentang dan peringatan setelah satu rasa lebih murah',
      (tester) async {
    final app = await openMenu(tester);
    await app.openTab('Paket');
    expect(find.byIcon(Icons.warning_amber), findsNothing);
    expect(
        inside(bundleCard('Paket 3 Klasik'),
            'Beli satuan ${formatRupiah(18000)}'),
        findsOneWidget);
    await app.openTab('Satuan');
    await moreMenu(app, 'Klasik Original', 'Ubah rasa');
    await app.type(field('Harga per pcs'), '5000');
    await app.tapText('Simpan');
    await app.openTab('Paket');
    final range = 'Beli satuan ${formatRupiah(15000)} sampai '
        '${formatRupiah(18000)}';
    expect(inside(bundleCard('Paket 3 Klasik'), range), findsOneWidget);
    expect(
        inside(bundleCard('Paket 3 Klasik'),
            'Lebih mahal ${formatRupiah(1000)} dari rasa termurah'),
        findsOneWidget);
    await app.tap(action('Ubah harga Paket 3 Klasik'));
    expect(find.text(range), findsOneWidget);
    await app.type(field('Harga paket baru'), '15000');
    expect(find.text('Sama dengan beli satuan rasa termurah'), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber), findsNothing);
    await app.close();
  });

  for (final (form, open, fill)
      in <(Type, Future<void> Function(AppTester), Map<String, String>)>[
    (
      AddMenuScreen,
      (app) => app.tapText('Tambah menu lain'),
      {'Nama menu': 'Saltbread'}
    ),
    (
      FlavorFormScreen,
      (app) => moreMenu(app, 'Klasik Original', 'Ubah rasa'),
      {'Nama rasa': 'Matcha', 'Harga per pcs': '7000'}
    ),
    (
      AllPricesScreen,
      (app) => moreMenu(app, 'sub kategori Donat Klasik', 'Semua harga'),
      {'Harga baru per pcs': '7000'}
    ),
    (
      RenameScreen,
      (app) => moreMenu(app, 'kategori Donat', 'Edit kategori'),
      {'Nama kategori': 'Donut'}
    ),
    (
      BundlePriceScreen,
      (app) async {
        await app.openTab('Paket');
        await app.tap(action('Ubah harga Paket 3 Klasik'));
      },
      {'Harga paket baru': '15000'}
    ),
  ]) {
    testWidgets('terkunci saat menyimpan $form: layar login utuh',
        (tester) async {
      final app = await openMenu(tester);
      await open(app);
      for (final MapEntry(:key, :value) in fill.entries) {
        await app.type(field(key), value);
      }
      await app.tapAndLock(find.text('Simpan'));
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(form), findsNothing);
      expect(find.byType(FlavorFormScreen), findsNothing);
      expect(tester.takeException(), isNull);
      app.container.read(sessionProvider.notifier).start(app.shop.sari);
      await app.settle();
      expect(find.byType(HomeScreen), findsOneWidget);
      await app.close();
    });
  }

  testWidgets('terkunci saat form atau konfirmasi terbuka', (tester) async {
    final app = await openMenu(tester);
    await moreMenu(app, 'kategori Donat', 'Berhenti jual');
    await app.lock();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(LoginScreen), findsOneWidget);
    final categories =
        await app.db(() => app.shop.db.select(app.shop.db.categories).get());
    expect(categories.every((c) => c.isActive), isTrue);
    await app.close();
  });

  testWidgets('pindah rasa yang masih bersisa ke Donat: sisanya disebut',
      (tester) async {
    final app = await openMenu(tester,
        stock: {'Donat': 3}, arrange: (shop) => shop.addSaltbread(stock: 4));
    await moreMenu(app, 'Saltbread Original', 'Ubah rasa');
    await app.tapText('Sub kategori: Saltbread');
    await app.tap(inside(find.byType(AlertDialog), 'Topping'));
    expect(find.textContaining('memakai stok Donat. Sisa 4 pcs di stok lamanya'),
        findsOneWidget);
    await app.tapText('Simpan');
    await app.back();
    await app.tapText('Stok hari ini');
    expect(find.text('Sisa dari rasa yang sudah pindah'), findsOneWidget);
    expect(find.text('Sisa 4'), findsOneWidget);
    await app.close();
  });

  testWidgets('layar stok: rasa menu lain bisa ditandai habis',
      (tester) async {
    final app = await AppTester.start(tester,
        size: const Size(1280, 4000),
        arrange: (shop) => shop.addSaltbread(stock: 2));
    await app.tapText('Stok hari ini');
    await app.tap(find.text('Habis').last);
    expect(find.text('Tersimpan: Saltbread Original habis hari ini.'),
        findsOneWidget);
    await app.back();
    await app.openCashier();
    await app.openTab('Saltbread');
    expect(inTile('Saltbread Original', 'Habis hari ini'), findsOneWidget);
    await app.close();
  });

  for (final size in [phone, tablet]) {
    testWidgets('teks besar tanpa overflow di $size, sentuh >= 48',
        (tester) async {
      final app =
          await openMenu(tester, size: size, textScale: 2, arrange: (shop) async {
        await shop.addSaltbread();
        final category = shop.products['Donat Klasik']!.categoryId!;
        await shop.setPrice('Klasik Original', 5000);
        await shop.menu.setCategoryActive(
            actor: shop.owner, categoryId: category, active: false);
        await shop.menu.setFlavorActive(
            actor: shop.owner,
            flavorId: shop.flavors['Bomboloni Premium Pistachio kunafa']!.id,
            active: false);
      });
      for (final button in find
          .byWidgetPredicate(
              (w) => w is ButtonStyleButton || w is PopupMenuButton)
          .evaluate()) {
        expect(button.size!.shortestSide, greaterThanOrEqualTo(48));
      }
      await moreMenu(app, 'kategori Bomboloni', 'Berhenti jual');
      await app.tapText('Batal');
      await moreMenu(
          app, 'Bomboloni Premium Pistachio kunafa', 'Ubah rasa');
      await app.tapText('Sub kategori: Bomboloni Premium');
      await app.tap(inside(find.byType(AlertDialog), 'Topping'));
      expect(find.textContaining('Pindah dari'), findsOneWidget);
      await app.back();
      await moreMenu(app, 'sub kategori Donat Klasik', 'Semua harga');
      await app.back();
      await moreMenu(app, 'kategori Saltbread', 'Edit kategori');
      await app.back();
      await app.tap(action('Tambah sub kategori di Bomboloni'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await app.type(field('Nama sub kategori'), 'Premium');
      await app.tapText('Simpan');
      expect(find.textContaining('sudah dipakai'), findsOneWidget);
      tester.view.resetViewInsets();
      await app.back();
      await app.openTab('Paket');
      await app.tap(action('Ubah harga Paket Klasik + Bomboloni Premium'));
      await app.type(field('Harga paket baru'), '99000');
      expect(find.textContaining('Lebih mahal'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await app.close();
    });
  }
}
