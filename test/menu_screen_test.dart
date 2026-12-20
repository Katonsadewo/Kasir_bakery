import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/features/auth/login_screen.dart';
import 'package:kasir_donat/features/cashier/receipt_screen.dart';
import 'package:kasir_donat/features/home/home_screen.dart';
import 'package:kasir_donat/features/menu/add_menu_screen.dart';
import 'package:kasir_donat/features/menu/bundle_prices_tab.dart';
import 'package:kasir_donat/features/menu/flavor_form_screen.dart';
import 'package:kasir_donat/features/menu/menu_screen.dart';
import 'package:kasir_donat/features/menu/price_form_screens.dart';
import 'package:kasir_donat/features/menu/singles_menu_tab.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'widget_helpers.dart';

/// Bagian satu sub kategori, misal "Donat Topping".
Finder section(String name) => find.byWidgetPredicate(
    (w) => w is SubcategorySection && w.single.product.name == name);

Finder bundleCard(String name) => find.byWidgetPredicate(
    (w) => w is BundlePriceCard && w.bundle.product.name == name);

Finder inside(Finder parent, String text) =>
    find.descendant(of: parent, matching: find.text(text));

/// Tombol aksi owner, misal action('Berhenti jual Donat').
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

  Future<void> flavorMenu(AppTester app, String flavor, String item) async {
    await app.tap(find.byTooltip('Atur $flavor'));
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
    expect(inside(section('Saltbread'), '${formatRupiah(15000)} / pcs'),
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
    expect(action('Ubah harga Donat Klasik'), findsOneWidget);
    await app.close();
  });

  testWidgets('tambah Saltbread dan rasanya, lalu terjual saat stok 0',
      (tester) async {
    final app = await openMenu(tester, size: phone);
    await app.tapText('Tambah menu lain');
    expect(find.textContaining('Tanpa hitungan stok'), findsOneWidget);
    expect(find.textContaining('tidak bisa diubah'), findsOneWidget);
    expect(isEnabled(tester, 'Simpan'), isFalse);
    await app.type(field('Nama menu'), '  ');
    await app.type(field('Harga per pcs'), '0');
    expect(isEnabled(tester, 'Simpan'), isFalse);
    await app.type(field('Nama menu'), 'Saltbread');
    expect(find.text('Harga harus lebih dari 0.'), findsOneWidget);
    expect(isEnabled(tester, 'Simpan'), isFalse);
    await app.type(field('Harga per pcs'), '15000');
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
    await app.tapText('Simpan');
    expect(inside(section('Saltbread'), 'Original'), findsOneWidget);
    expect(find.textContaining('Belum tampil'), findsNothing);

    await sellAsCashier(app);
    expect(find.text('Sisa Donat 0'), findsOneWidget);
    await app.openTab('Saltbread');
    await app.tap(tile('Saltbread Original'));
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
    await app.type(field('Harga per pcs'), '8000');
    await app.tapText('Simpan');
    expect(find.text('Donat Isi tersimpan'), findsOneWidget);
    await app.type(field('Nama rasa'), 'Coklat');
    await app.tapText('Simpan');

    await sellAsCashier(app);
    await app.openTab('Isi');
    await app.tap(tile('Isi Coklat'));
    expect(find.text('Sisa Donat 2'), findsOneWidget);
    expect(isEnabled(tester, pay(8000)), isTrue);
    await app.close();
  });

  testWidgets('tambah dan ubah rasa Topping, dengan warna', (tester) async {
    final semantics = tester.ensureSemantics();
    final app = await openMenu(tester, size: phone, stock: {'Donat': 3});
    await app.tap(action('Tambah rasa Donat Topping'));
    await app.type(field('Nama rasa'), 'Matcha');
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

    await flavorMenu(app, 'Topping Matcha', 'Ubah nama dan warna');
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
    expect(app.cart.total, 9000);
    await app.close();
    semantics.dispose();
  });

  testWidgets('ubah harga satuan: diberi tahu paket tidak ikut berubah',
      (tester) async {
    final app = await openMenu(tester, stock: {'Donat': 3});
    await app.tap(action('Ubah harga Donat Klasik'));
    expect(
        find.textContaining('Harga paket tidak ikut berubah'), findsOneWidget);
    expect(typed(tester, 'Harga baru per pcs'), '6.000');
    for (final price in ['', '0']) {
      await app.type(field('Harga baru per pcs'), price);
      expect(isEnabled(tester, 'Simpan'), isFalse);
    }
    await app.type(field('Harga baru per pcs'), '7000');
    await app.tapText('Simpan');
    expect(inside(section('Donat Klasik'), '${formatRupiah(7000)} / pcs'),
        findsOneWidget);
    await app.openTab('Paket');
    expect(inside(bundleCard('Paket 3 Klasik'), formatRupiah(16000)),
        findsOneWidget);

    await sellAsCashier(app);
    await app.tap(tile('Klasik Original'));
    expect(app.cart.total, 7000);
    await app.close();
  });

  testWidgets('berhenti jual dan jual lagi: rasa', (tester) async {
    final app = await openMenu(tester, stock: {'Donat': 3});
    await flavorMenu(app, 'Topping Oreo', 'Berhenti jual');
    expect(find.text('Berhenti jual Topping Oreo?'), findsOneWidget);
    await app.tapText('Batal');
    expect(find.text('Berhenti dijual'), findsNothing);
    await flavorMenu(app, 'Topping Oreo', 'Berhenti jual');
    await app.tap(find.widgetWithText(FilledButton, 'Berhenti jual'));
    expect(
        inside(section('Donat Topping'), 'Berhenti dijual'), findsOneWidget);

    await sellAsCashier(app);
    await app.openTab('Topping');
    expect(tile('Topping Lotus'), findsOneWidget);
    expect(tile('Topping Oreo'), findsNothing);

    await app.switchTo(app.shop.owner);
    await app.tapText('Menu dan harga');
    await flavorMenu(app, 'Topping Oreo', 'Jual lagi');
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
    await flavorMenu(app, 'Bomboloni Classic Strawberry', 'Berhenti jual');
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
          of: find.byType(TabBar), matching: find.text(label));

      await app.tap(action('Berhenti jual $name'));
      expect(find.textContaining('paket yang memakainya juga tidak tampil'),
          findsOneWidget);
      await app.tap(find.widgetWithText(FilledButton, 'Berhenti jual'));
      expect(action('Jual lagi $name'), findsOneWidget);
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
      await app.tap(action('Jual lagi $name'));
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
    await app.type(field('Harga per pcs'), '9000');
    await app.type(field('Nama menu'), 'topping');
    // Tombol simpan dan galatnya terlihat di atas keyboard.
    expect(tester.getBottomLeft(find.text('Simpan')).dy,
        lessThan(phone.height - 300));
    await tester.tap(find.text('Simpan'));
    await app.settle();
    final error = find.textContaining('"topping" sudah dipakai');
    expect(tester.getBottomLeft(error).dy, lessThan(phone.height - 300));
    expect(typed(tester, 'Nama menu'), 'topping');
    expect(typed(tester, 'Harga per pcs'), '9.000');
    await app.type(field('Nama menu'), 'Cheese Cake');
    await app.tapText('Simpan');
    expect(find.text('Cheese Cake tersimpan'), findsOneWidget);
    await app.back();

    await app.tap(action('Tambah rasa Donat Topping'));
    await app.type(field('Nama rasa'), 'OREO');
    await app.tapText('Simpan');
    expect(find.textContaining('"OREO" sudah dipakai'), findsOneWidget);
    expect(find.byType(FlavorFormScreen), findsOneWidget);
    expect(typed(tester, 'Nama rasa'), 'OREO');
    await app.close();
  });

  testWidgets('ketuk ganda Simpan hanya menyimpan sekali', (tester) async {
    final app = await openMenu(tester);
    await app.tap(action('Tambah rasa Donat Topping'));
    await app.type(field('Nama rasa'), 'Matcha');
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
        find.text('Total beli satuan ${formatRupiah(18000)}'), findsOneWidget);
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
    final warning =
        'Lebih mahal ${formatRupiah(2000)} dari beli satuan';
    expect(find.text(warning), findsOneWidget);
    expect(find.byIcon(Icons.warning_amber), findsOneWidget);
    await app.tapText('Simpan');
    expect(inside(bundleCard('Paket 3 Klasik'), formatRupiah(20000)),
        findsOneWidget);
    expect(inside(bundleCard('Paket 3 Klasik'), warning), findsOneWidget);
    expect(find.text('1 paket lebih mahal daripada beli satuan.'),
        findsOneWidget);
    await app.close();
  });

  testWidgets('peringatan paket muncul setelah harga satuan diturunkan',
      (tester) async {
    final app = await openMenu(tester);
    await app.openTab('Paket');
    expect(find.byIcon(Icons.warning_amber), findsNothing);
    await app.openTab('Satuan');
    await app.tap(action('Ubah harga Donat Klasik'));
    await app.type(field('Harga baru per pcs'), '5000');
    await app.tapText('Simpan');
    await app.openTab('Paket');
    expect(
        inside(bundleCard('Paket 3 Klasik'),
            'Lebih mahal ${formatRupiah(1000)} dari beli satuan'),
        findsOneWidget);
    await app.close();
  });

  for (final (form, open, fill) in <(Type, Finder, Map<String, String>)>[
    (
      AddMenuScreen,
      find.text('Tambah menu lain'),
      {'Nama menu': 'Saltbread', 'Harga per pcs': '15000'}
    ),
    (
      FlavorFormScreen,
      action('Tambah rasa Donat Klasik'),
      {'Nama rasa': 'Matcha'}
    ),
    (
      SubcategoryPriceScreen,
      action('Ubah harga Donat Klasik'),
      {'Harga baru per pcs': '7000'}
    ),
  ]) {
    testWidgets('terkunci saat menyimpan $form: layar login utuh',
        (tester) async {
      final app = await openMenu(tester);
      await app.tap(open);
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
    await app.tap(action('Berhenti jual Donat'));
    await app.lock();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.byType(LoginScreen), findsOneWidget);
    final categories =
        await app.db(() => app.shop.db.select(app.shop.db.categories).get());
    expect(categories.every((c) => c.isActive), isTrue);
    await app.close();
  });

  testWidgets('layar stok: rasa menu lain bisa ditandai habis',
      (tester) async {
    final app = await AppTester.start(tester,
        size: tablet, arrange: (shop) => shop.addSaltbread());
    await app.tapText('Stok hari ini');
    await tester.scrollUntilVisible(find.text('Saltbread'), 300,
        scrollable: find
            .descendant(
                of: find.byType(ListView), matching: find.byType(Scrollable))
            .first);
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
        await shop.menu.setSubcategoryPrice(
            actor: shop.owner,
            subcategoryId: shop.products['Donat Klasik']!.id,
            price: 5000);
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
      await app.tap(action('Berhenti jual Bomboloni'));
      await app.tapText('Batal');
      await flavorMenu(
          app, 'Bomboloni Premium Pistachio kunafa', 'Ubah nama dan warna');
      await app.back();
      await app.tap(action('Ubah harga Bomboloni Premium'));
      await app.back();
      await app.tap(action('Tambah sub kategori di Bomboloni'));
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await app.type(field('Harga per pcs'), '9000');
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
