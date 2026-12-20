import 'dart:convert';

import 'package:drift/drift.dart' show TableInfo, Value;
import 'package:excel_community/excel_community.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/ids.dart';
import 'package:kasir_donat/core/time.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/export/report_excel.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/domain/cart.dart';
import 'package:kasir_donat/domain/flavor_shape.dart';
import 'package:kasir_donat/domain/report_period.dart';

import 'helpers.dart';

void main() {
  late TestShop shop;
  late AppDatabase db;
  final donat = menuId('category', 'Donat');
  final bomboloni = menuId('category', 'Bomboloni');
  final blue = flavorPalette[8].argb;

  setUp(() async {
    shop = await TestShop.open();
    db = shop.db;
    await shop.shifts.openShift(user: shop.sari, openingCash: 0);
  });
  tearDown(() => db.close());

  String product(String name) => shop.products[name]!.id;
  String flavor(String name) => shop.flavors[name]!.id;
  Future<FullMenu> menu() => shop.menu.load();
  Future<List<String>> tabs() async =>
      [for (final t in (await menu()).forSale.tabs) t.label];

  Future<Product> addSub(String category, String name) =>
      shop.menu.addSubcategory(
          actor: shop.owner, categoryId: category, name: name);
  Future<Flavor> addFlavor(String subcategory, String name,
          [int price = 8000]) =>
      shop.menu.addFlavor(
          actor: shop.owner,
          subcategoryId: product(subcategory),
          name: name,
          price: price,
          color: blue);

  /// Mengubah hanya yang disebut; [to] = nama lengkap sub kategori tujuan.
  Future<void> edit(String label,
      {String? name, int? price, int? color, String? to}) async {
    final now = await (db.select(db.flavors)
          ..where((t) => t.id.equals(flavor(label))))
        .getSingle();
    await shop.menu.updateFlavor(
        actor: shop.owner,
        flavorId: now.id,
        subcategoryId: to == null ? now.productId : product(to),
        name: name ?? now.name,
        price: price ?? now.price,
        color: color ?? now.color);
  }

  Future<void> rename(String label, String name) =>
      edit(label, name: name, color: blue);
  Future<int> setPrice(String name, int price) => shop.menu.setAllFlavorPrices(
      actor: shop.owner, subcategoryId: product(name), price: price);
  /// Bentuk gambarnya tetap.
  Future<void> renameCategory(String id, String name) async {
    final now = await (db.select(db.categories)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    await shop.menu.updateCategory(
        actor: shop.owner,
        categoryId: id,
        name: name,
        shape: FlavorShape.parse(now?.shape));
  }

  Future<void> renameSub(String subcategory, String name) =>
      shop.menu.renameSubcategory(
          actor: shop.owner, subcategoryId: product(subcategory), name: name);
  Future<void> setBundlePrice(String name, int price) => shop.menu
      .setBundlePrice(actor: shop.owner, bundleId: product(name), price: price);
  Future<void> sellFlavor(String label, bool active) => shop.menu
      .setFlavorActive(
          actor: shop.owner, flavorId: flavor(label), active: active);
  Future<void> sellSub(String name, bool active) =>
      shop.menu.setSubcategoryActive(
          actor: shop.owner, subcategoryId: product(name), active: active);
  Future<void> sellCategory(String id, bool active) => shop.menu
      .setCategoryActive(actor: shop.owner, categoryId: id, active: active);

  Future<String> dump() async => [
        for (final TableInfo table in [
          db.stockItems,
          db.categories,
          db.products,
          db.flavors,
          db.bundleItems,
          db.auditLog,
        ])
          for (final row in await db
              .customSelect('SELECT * FROM ${table.actualTableName}')
              .get())
            '${row.data}',
      ].join('\n');

  group('Hak akses', () {
    test('kasir dan owner palsu ditolak di setiap aksi, tanpa perubahan',
        () async {
      final before = await dump();
      for (final actor in [shop.sari, shop.sari.copyWith(role: 'owner')]) {
        final m = shop.menu;
        for (final action in <Future<Object?> Function()>[
          () => m.addCategory(actor: actor, name: 'Saltbread'),
          () => m.addSubcategory(
              actor: actor, categoryId: donat, name: 'Isi'),
          () => m.updateCategory(
              actor: actor,
              categoryId: donat,
              name: 'Kue',
              shape: FlavorShape.donut),
          () => m.updateCategory(
              actor: actor,
              categoryId: donat,
              name: 'Donat',
              shape: FlavorShape.cake),
          () => m.renameSubcategory(
              actor: actor,
              subcategoryId: product('Donat Topping'),
              name: 'Isi'),
          () => m.addFlavor(
              actor: actor,
              subcategoryId: product('Donat Topping'),
              name: 'Baru',
              price: 1,
              color: blue),
          () => m.updateFlavor(
              actor: actor,
              flavorId: flavor('Topping Oreo'),
              subcategoryId: product('Bomboloni Classic'),
              name: 'Baru',
              price: 1,
              color: blue),
          () => m.setAllFlavorPrices(
              actor: actor, subcategoryId: product('Donat Topping'), price: 1),
          () => m.setBundlePrice(
              actor: actor, bundleId: product('Paket 3 Topping'), price: 1),
          () => m.setCategoryActive(
              actor: actor, categoryId: donat, active: false),
          () => m.setSubcategoryActive(
              actor: actor,
              subcategoryId: product('Donat Topping'),
              active: false),
          () => m.setFlavorActive(
              actor: actor, flavorId: flavor('Topping Oreo'), active: false),
        ]) {
          await expectLater(action(), throwsApp('Hanya owner'));
        }
      }
      expect(await dump(), before);
    });
  });

  group('Tambah', () {
    test('rasa baru Topping mengurangi stok Donat', () async {
      await shop.produce({'Donat': 10});
      final added = await addFlavor('Donat Topping', '  Matcha   crunch ');
      expect((added.name, added.color, added.isActive),
          ('Matcha crunch', blue, true));
      expect(added.id, matches(RegExp(r'^.{14}4')), reason: 'UUID acak');
      await shop.readMenu();
      await shop.sell([
        shop.single('Topping Matcha crunch', 2),
        shop.bundle('Paket 3 Topping', {'Topping Matcha crunch': 3}),
      ]);
      expect((await shop.level('Donat')).available, 5);
    });

    test('sub kategori Donat baru: tab sendiri dan mengurangi stok Donat',
        () async {
      expect(await tabs(), ['Klasik', 'Topping', 'Bomboloni']);
      final added = await addSub(donat, ' Isi ');
      expect((added.name, added.price), ('Isi', null));
      // Belum punya rasa, jadi belum tampil di kasir.
      expect(await tabs(), ['Klasik', 'Topping', 'Bomboloni']);
      await shop.readMenu();
      await addFlavor('Donat Isi', 'Coklat');
      await shop.readMenu();
      expect(await tabs(), ['Klasik', 'Topping', 'Isi', 'Bomboloni']);

      await shop.produce({'Donat': 10});
      await shop.sell([shop.single('Isi Coklat', 4)]);
      expect((await shop.level('Donat')).available, 6);
      await expectLater(shop.sell([shop.single('Isi Coklat', 7)]),
          throwsApp('Stok Donat tinggal 6'));
    });

    test('sub kategori Bomboloni baru masuk tab Bomboloni', () async {
      await addSub(bomboloni, 'Mini');
      await shop.readMenu();
      await addFlavor('Bomboloni Mini', 'Coklat');
      await shop.readMenu();
      final tab = (await menu()).forSale.tabs.last;
      expect((tab.label, tab.showTitles), ('Bomboloni', true));
      expect(tab.singles.map((s) => s.name), ['Classic', 'Premium', 'Mini']);
      await shop.produce({'Bomboloni': 3});
      await shop.sell([shop.single('Bomboloni Mini Coklat', 3)]);
      expect((await shop.level('Bomboloni')).available, 0);
    });

    test('menu lain: stok sendiri per rasa, dengan satu tab per menu',
        () async {
      await shop.addSaltbread();
      final cake = await shop.menu
          .addCategory(actor: shop.owner, name: 'Cheese Cake');
      await shop.readMenu();
      await addFlavor('Cheese Cake', 'Blueberry', 35000);
      await shop.readMenu();
      expect(await tabs(),
          ['Klasik', 'Topping', 'Bomboloni', 'Saltbread', 'Cheese Cake']);
      final tab = (await menu()).forSale.tabs.last;
      expect((tab.id, tab.showTitles), (cake.categoryId, false));
      expect(tab.singles.single.name, 'Cheese Cake');

      // Langsung punya stok, mulai dari 0, jadi belum bisa dijual.
      final bread = shop.flavors['Saltbread Original']!;
      expect(bread.stockItemId, menuId('stock', bread.id));
      await expectLater(shop.sell([shop.single('Saltbread Original', 1)]),
          throwsApp('Stok Saltbread Original tinggal 0'));
      await shop.produce({'Saltbread Original': 2, 'Cheese Cake Blueberry': 5});
      final id = await shop.sell([
        shop.single('Saltbread Original', 2),
        shop.single('Cheese Cake Blueberry', 1),
      ]);
      final receipt = await shop.sales.receiptOf(id, viewer: shop.sari);
      expect(receipt.sale.total, 65000);
      expect(receipt.items.map((i) => i.item.productName),
          ['Saltbread', 'Cheese Cake']);
      expect(
          receipt.items
              .expand((i) => i.flavors)
              .map((f) => (f.flavorName, f.stockItemId)),
          [
            ('Saltbread Original', bread.stockItemId),
            (
              'Cheese Cake Blueberry',
              shop.flavors['Cheese Cake Blueberry']!.stockItemId
            ),
          ]);
      expect((await shop.level('Donat')).sold, 0);

      final report =
          await shop.reports.daily(actor: shop.owner, businessDate: '2026-12-19');
      expect(report.total, 65000);
      expect(report.stock.map((s) => (s.name, s.closing)),
          [('Saltbread Original', 0), ('Cheese Cake Blueberry', 4)]);
      expect(report.products.map((p) => p.name), ['Saltbread', 'Cheese Cake']);

      // Tetap bisa ditandai habis untuk hari ini.
      await shop.markSoldOut('Cheese Cake Blueberry');
      await expectLater(shop.sell([shop.single('Cheese Cake Blueberry', 1)]),
          throwsApp('ditandai habis'));
    });

    test('satu rasa menu lain habis tidak memengaruhi rasa lain', () async {
      await shop.addSaltbread(stock: 1);
      await addFlavor('Saltbread', 'Keju');
      await shop.readMenu();
      await shop.produce({'Saltbread Keju': 3});
      await shop.sell([shop.single('Saltbread Original', 1)]);
      await expectLater(shop.sell([shop.single('Saltbread Original', 1)]),
          throwsApp('Saltbread Original'));
      await shop.sell([shop.single('Saltbread Keju', 3)]);
      expect((await shop.level('Saltbread Keju')).available, 0);
    });

    test('daftar stok: induk dulu, lalu menu lain per kategori', () async {
      await shop.addSaltbread();
      await shop.menu.addCategory(actor: shop.owner, name: 'Kopi');
      await shop.readMenu();
      await addFlavor('Kopi', 'Susu');
      await addFlavor('Saltbread', 'Keju');
      await shop.readMenu();
      Future<List<(String?, List<String>)>> sections() async => [
            for (final s in stockSections(
                (await shop.stock.levels(businessDateOf(shop.now))).values))
              (s.title, [for (final l in s.levels) l.name]),
          ];
      Future<void> expectSections(List<(String?, List<String>)> expected) async {
        final actual = await sections();
        expect(actual.map((s) => s.$1), expected.map((s) => s.$1));
        expect(actual.map((s) => s.$2), expected.map((s) => s.$2));
      }

      await expectSections([
        (null, ['Donat', 'Bomboloni']),
        ('Saltbread', ['Saltbread Original', 'Saltbread Keju']),
        ('Kopi', ['Kopi Susu']),
      ]);
      // Yang berhenti dijual tetap tampil selama bersisa.
      await shop.produce({'Saltbread Keju': 2});
      await sellSub('Saltbread', false);
      shop.now = wib(20, 8);
      await shop.discard({'Saltbread Keju': 1});
      shop.now = wib(21, 8);
      await expectSections([
        (null, ['Donat', 'Bomboloni']),
        ('Saltbread', ['Saltbread Keju']),
        ('Kopi', ['Kopi Susu']),
      ]);
      await shop.discard({'Saltbread Keju': 1});
      shop.now = wib(22, 8);
      await expectSections([
        (null, ['Donat', 'Bomboloni']),
        ('Kopi', ['Kopi Susu']),
      ]);
    });

    test('id induk yang salah atau milik paket ditolak', () async {
      await expectLater(addSub('x', 'Isi'), throwsApp('Kategori tidak'));
      await expectLater(addFlavor('Paket 3 Topping', 'Baru'),
          throwsApp('Sub kategori tidak'));
      await expectLater(
          setPrice('Paket 3 Topping', 1000), throwsApp('Sub kategori tidak'));
      await expectLater(
          setBundlePrice('Donat Topping', 1000), throwsApp('Paket tidak'));
      await expectLater(
          sellSub('Paket 3 Topping', false), throwsApp('Sub kategori tidak'));
      await expectLater(
          shop.menu.updateFlavor(
              actor: shop.owner,
              flavorId: 'x',
              subcategoryId: product('Donat Topping'),
              name: 'A',
              price: 1000,
              color: blue),
          throwsApp('Rasa tidak'));
      await expectLater(edit('Topping Oreo', to: 'Paket 3 Topping'),
          throwsApp('Sub kategori tidak'));
      await expectLater(
          renameCategory('x', 'Kue'), throwsApp('Kategori tidak'));
      await expectLater(renameSub('Paket 3 Topping', 'Kue'),
          throwsApp('Sub kategori tidak'));
    });
  });

  group('Nama, harga, dan warna', () {
    test('nama kembar ditolak', () async {
      for (final name in [
        ' donat',
        'DONAT  topping',
        // Sama dengan nama pendek Donat Topping di struk dan tab.
        'Topping',
        'Paket Mix Donat',
        'paket',
      ]) {
        await expectLater(
            shop.menu.addCategory(actor: shop.owner, name: name),
            throwsApp('sudah dipakai'),
            reason: name);
      }
      for (final name in ['topping', 'Donat Klasik', 'Donat', 'Bomboloni']) {
        await expectLater(addSub(donat, name), throwsApp('sudah dipakai'),
            reason: name);
      }
      for (final name in ['oreo', 'Topping Oreo']) {
        await expectLater(addFlavor('Donat Topping', name),
            throwsApp('Nama "$name" sudah dipakai.'));
        await expectLater(
            rename('Topping Keju', name), throwsApp('sudah dipakai'));
      }
      // Di tempat lain boleh.
      await addFlavor('Donat Klasik', 'Oreo');
      await addSub(bomboloni, 'Topping');
      // Hanya mengubah huruf besar namanya sendiri juga boleh.
      await rename('Topping Oreo', 'OREO');
    });

    test('kembar dengan yang berhenti dijual: disarankan jual lagi', () async {
      await sellFlavor('Topping Oreo', false);
      await expectLater(
          addFlavor('Donat Topping', 'Oreo'), throwsApp('Jual lagi'));
      await sellCategory(donat, false);
      await expectLater(addSub(donat, 'Topping'), throwsApp('Jual lagi'));
    });

    test('nama kosong atau terlalu panjang ditolak', () async {
      for (final (name, message) in [
        ('  ', 'wajib diisi'),
        ('x' * 41, 'paling panjang 40'),
      ]) {
        await expectLater(
            shop.menu.addCategory(actor: shop.owner, name: name),
            throwsApp(message));
        await expectLater(addSub(donat, name), throwsApp(message));
        await expectLater(addFlavor('Donat Topping', name), throwsApp(message));
        await expectLater(rename('Topping Oreo', name), throwsApp(message));
      }
    });

    test('harga 0, minus, atau terlalu besar ditolak', () async {
      final before = await dump();
      for (final (price, message) in [
        (0, 'lebih dari 0'),
        (-1000, 'lebih dari 0'),
        (maxPrice + 1, 'paling banyak'),
      ]) {
        await expectLater(
            addFlavor('Donat Topping', 'Baru', price), throwsApp(message));
        await expectLater(
            edit('Topping Oreo', price: price), throwsApp(message));
        await expectLater(setPrice('Donat Topping', price), throwsApp(message));
        await expectLater(
            setBundlePrice('Paket 3 Topping', price), throwsApp(message));
      }
      expect(await dump(), before);
    });

    test('warna di luar palet ditolak', () async {
      for (final action in [
        () => shop.menu.addFlavor(
            actor: shop.owner,
            subcategoryId: product('Donat Topping'),
            name: 'Baru',
            price: 1000,
            color: 0x123456),
        () => edit('Topping Oreo', color: 0),
      ]) {
        await expectLater(action(), throwsApp('warna'));
      }
    });

    test('nama lengkap dan label rasa', () {
      String full(String category, String subcategory) =>
          subcategoryFullName(category: category, subcategory: subcategory);
      expect(full('Donat', 'Topping'), 'Donat Topping');
      expect(full('Saltbread', 'saltbread'), 'saltbread');
      expect(full('Donat', 'Donat Isi'), 'Donat Isi');
      expect(full('Roti', 'Rotiku'), 'Roti Rotiku');

      String label(String category, String subcategory, String flavor,
              {bool tabs = false}) =>
          flavorLabel(
              category: category,
              separateTabs: tabs,
              subcategory: subcategory,
              flavor: flavor);
      expect(label('Donat', 'Topping', 'Oreo', tabs: true), 'Topping Oreo');
      expect(label('Donat', 'Topping', 'Topping Keju', tabs: true),
          'Topping Keju');
      expect(label('Donat', 'Klasik', 'Klasika', tabs: true),
          'Klasik Klasika');
      expect(label('Bomboloni', 'Classic', 'Vanila'),
          'Bomboloni Classic Vanila');
      expect(label('Bomboloni', 'Classic', 'Classic'), 'Bomboloni Classic');
      expect(label('Saltbread', 'Saltbread', 'Original'), 'Saltbread Original');
      expect(label('Saltbread', 'Saltbread', 'Saltbread'), 'Saltbread');
      expect(label('Saltbread', 'Saltbread', 'Saltbread Keju'),
          'Saltbread Keju');
      // Penandanya dari data, bukan nama "Donat".
      expect(label('Donat', 'Topping', 'Oreo'), 'Donat Topping Oreo');
    });
  });

  group('Catatan perubahan', () {
    test('updated_at serta nilai lama dan baru', () async {
      shop.now += 5000;
      await setPrice('Donat Topping', 9500);
      await setBundlePrice('Paket 3 Topping', 26000);
      await rename('Topping Oreo', 'Oreo Baru');
      await sellSub('Donat Klasik', false);
      await shop.readMenu();
      for (final name in ['Paket 3 Topping', 'Donat Klasik']) {
        expect(shop.products[name]!.updatedAt, shop.now, reason: name);
      }
      expect(shop.flavors['Topping Oreo Baru']!.updatedAt, shop.now);

      final prices = await shop.audit('change_price');
      expect(prices, hasLength(10 + 1));
      expect([prices.first, prices.last].map((a) => (a.userId, a.entity, a.entityId)), [
        (shop.owner.id, 'flavors', flavor('Topping Meses coklat')),
        (shop.owner.id, 'products', product('Paket 3 Topping')),
      ]);
      expect([prices.first, prices.last].map((a) => jsonDecode(a.detail!)), [
        {
          'name': 'Topping Meses coklat',
          'old': {'price': 9000},
          'new': {'price': 9500},
        },
        {
          'name': 'Paket 3 Topping',
          'old': {'price': 25000},
          'new': {'price': 26000},
        },
      ]);
      final renamed = jsonDecode(
          (await shop.audit('update_flavor')).single.detail!) as Map;
      final topping = {
        'price': 9500,
        'subcategory': 'Donat Topping',
        'subcategory_id': product('Donat Topping'),
      };
      expect(renamed['old'], {...topping, 'name': 'Oreo', 'color': 0xFF2B2B2B});
      expect(renamed['new'], {...topping, 'name': 'Oreo Baru', 'color': blue});
      final stopped =
          jsonDecode((await shop.audit('stop_selling')).single.detail!) as Map;
      expect(stopped['old'], {'is_active': true});
      expect(stopped['new'], {'is_active': false});
    });

    test('tanpa perubahan tidak dicatat', () async {
      final before = await dump();
      expect(await setPrice('Donat Topping', 9000), 0);
      await renameCategory(donat, ' Donat ');
      await renameSub('Donat Topping', 'Topping');
      await setBundlePrice('Paket 3 Topping', 25000);
      await sellFlavor('Topping Oreo', true);
      await sellSub('Donat Topping', true);
      await sellCategory(donat, true);
      await edit('Topping Oreo', name: ' Oreo ');
      expect(await dump(), before);
    });
  });

  test('laporan, struk, dan Excel lama tidak berubah', () async {
    await shop.produce({'Donat': 20});
    final id = await shop.sell([
      shop.single('Topping Oreo', 2),
      shop.bundle('Paket 3 Topping', {'Topping Oreo': 3}),
    ]);

    Future<String> snapshot() async {
      final r = await shop.reports.period(
          actor: shop.owner, period: ReportPeriod.today('2026-12-19'));
      final receipt = await shop.sales.receiptOf(id, viewer: shop.owner);
      return [
        r.total,
        for (final p in r.products) (p.name, p.qty, p.total),
        for (final f in r.flavors) (f.name, f.qty),
        receipt.sale,
        for (final i in receipt.items) ...[i.item, ...i.flavors],
        for (final sheet in Excel.decodeBytes(buildReportExcel(r)).tables.values)
          for (final row in sheet.rows) [for (final c in row) '${c?.value}'],
      ].join('\n');
    }

    final before = await snapshot();
    expect(before, contains('Topping Oreo'));
    await setPrice('Donat Topping', 12000);
    await setBundlePrice('Paket 3 Topping', 30000);
    await rename('Topping Oreo', 'Biskuit');
    await shop.addSaltbread();
    expect(await snapshot(), before);

    await sellCategory(donat, false);
    expect(await snapshot(), before);
  });

  group('Harga per rasa', () {
    test('checkout campuran: beda harga, beda induk, paket, dan menu lain',
        () async {
      await shop.produce({'Donat': 20, 'Bomboloni': 10});
      await shop.addSaltbread(stock: 2);
      await edit('Topping Pistacio', price: 13000);
      await shop.readMenu();
      final id = await shop.sell([
        shop.single('Topping Oreo', 2),
        shop.single('Topping Pistacio', 3),
        shop.single('Bomboloni Premium Lotus', 1),
        shop.single('Saltbread Original', 2),
        // Rasa mahal di paket tetap harga paket.
        shop.bundle('Paket 3 Topping', {'Topping Pistacio': 3}),
      ]);
      final receipt = await shop.sales.receiptOf(id, viewer: shop.sari);
      expect(receipt.items.map((i) => (i.item.unitPrice, i.item.lineTotal)), [
        (9000, 18000),
        (13000, 39000),
        (12000, 12000),
        (15000, 30000),
        (25000, 25000),
      ]);
      expect(receipt.sale.total, 124000);
      expect(receipt.payment.amount, 124000);
      expect((await shop.level('Donat')).available, 12);
      expect((await shop.level('Bomboloni')).available, 9);
      final report = await shop.reports
          .daily(actor: shop.owner, businessDate: '2026-12-19');
      expect(report.products.firstWhere((p) => p.name == 'Donat Topping').total,
          57000);
    });

    test('Semua harga: juga yang berhenti dijual, hanya yang berubah dicatat',
        () async {
      await edit('Topping Oreo', price: 10000);
      await sellFlavor('Topping Keju', false);
      await shop.readMenu();
      final old = shop.flavors['Topping Oreo']!;
      shop.now += 5000;
      expect(await setPrice('Donat Topping', 10000), 9);
      await shop.readMenu();
      expect({
        for (final f in shop.singles['Donat Topping']!.flavors) f.price,
      }, {
        10000
      });
      expect(shop.flavors['Topping Keju']!.price, 10000);
      expect(shop.flavors['Topping Oreo'], old);
      expect(shop.flavors['Topping Keju']!.updatedAt, shop.now);
      expect(shop.flavors['Klasik Original']!.price, 6000);
      expect(await shop.audit('change_price'), hasLength(9));
      expect(shop.products['Paket 3 Topping']!.price, 25000);

      await addSub(donat, 'Isi');
      await shop.readMenu();
      expect(await setPrice('Donat Isi', 5000), 0);
    });
  });

  group('Pindah rasa', () {
    test('Donat ke Bomboloni: stok yang dipakai berubah, penjualan lama tidak',
        () async {
      await shop.produce({'Donat': 20, 'Bomboloni': 10});
      final id = await shop.sell([
        shop.single('Topping Oreo', 2),
        shop.bundle('Paket 3 Topping', {'Topping Oreo': 3}),
      ]);
      await shop.markSoldOut('Topping Oreo');

      Future<String> snapshot() async {
        final r = await shop.reports.period(
            actor: shop.owner, period: ReportPeriod.today('2026-12-19'));
        final receipt = await shop.sales.receiptOf(id, viewer: shop.owner);
        return [
          r.total,
          for (final p in r.products) (p.name, p.qty, p.total),
          for (final f in r.flavors) (f.name, f.qty),
          for (final s in r.stock) (s.name, s.level.produced, s.level.sold),
          receipt.sale,
          for (final i in receipt.items) ...[i.item, ...i.flavors],
          for (final sheet
              in Excel.decodeBytes(buildReportExcel(r)).tables.values)
            for (final row in sheet.rows) [for (final c in row) '${c?.value}'],
        ].join('\n');
      }

      final before = await snapshot();
      final oreo = flavor('Topping Oreo');
      await edit('Topping Oreo',
          to: 'Bomboloni Classic', name: 'Oreo krim', price: 11000);
      expect(await snapshot(), before);
      await shop.readMenu();
      final moved = shop.flavors['Bomboloni Classic Oreo krim']!;
      expect((moved.id, moved.price), (oreo, 11000));
      expect(shop.singles['Bomboloni Classic']!.flavors.last, moved);
      expect((await shop.level('Donat')).available, 15);
      final audit =
          jsonDecode((await shop.audit('update_flavor')).single.detail!) as Map;
      expect((audit['old']['subcategory'], audit['new']['subcategory']),
          ('Donat Topping', 'Bomboloni Classic'));

      // Tanda habis hari ini ikut.
      const label = 'Bomboloni Classic Oreo krim';
      await expectLater(
          shop.sell([shop.single(label, 1)]), throwsApp('ditandai habis'));
      await shop.markSoldOut(label, soldOut: false);
      await shop.sell([
        shop.single(label, 2),
        shop.bundle('Paket 3 Bomboloni Classic', {label: 3}),
      ]);
      expect((await shop.level('Donat')).available, 15);
      expect((await shop.level('Bomboloni')).available, 5);
      await expectLater(
          shop.sell([
            shop.bundle('Paket 3 Topping', {label: 3})
          ]),
          throwsApp('belum sesuai isinya'));

      // Nama lama dan baru terpisah di laporan; void kembali ke stok lama.
      final report = await shop.reports
          .daily(actor: shop.owner, businessDate: '2026-12-19');
      expect(report.flavors.map((f) => (f.name, f.qty)),
          [('Topping Oreo', 5), (label, 5)]);
      await shop.voidSale(id);
      expect((await shop.level('Donat')).available, 20);
      expect((await shop.level('Bomboloni')).available, 5);
    });

    test('nama kembar di tujuan ditolak, tanpa perubahan', () async {
      final before = await dump();
      await expectLater(edit('Topping Lotus', to: 'Bomboloni Premium'),
          throwsApp('Nama "Lotus" sudah dipakai'));
      expect(await dump(), before);
      await edit('Topping Lotus', to: 'Bomboloni Premium', name: 'Lotus gula');
    });

    test('keterangan untuk form', () async {
      await shop.addSaltbread();
      var levels = await shop.stock.levels('2026-12-19');
      FlavorMove? move(FullMenu m, String label, String to) => m.moveOf(
          flavorId: flavor(label), toId: product(to), levels: levels);
      final m = await menu();
      expect(move(m, 'Topping Oreo', 'Donat Topping'), isNull);
      expect(move(m, 'Topping Oreo', 'Paket 3 Topping'), isNull);
      final inside = move(m, 'Topping Oreo', 'Donat Klasik')!;
      expect((inside.changesStock, inside.stockNote), (false, null));
      expect(inside.hiddenBundles, isEmpty);
      expect(
          move(m, 'Topping Oreo', 'Bomboloni Classic')!.stockNote,
          'Setelah dipindah, rasa ini memakai stok Bomboloni. '
          'Penjualan lama tetap di stok Donat.');
      expect(move(m, 'Topping Oreo', 'Saltbread')!.stockNote,
          'Setelah dipindah, rasa ini memakai stoknya sendiri, sekarang 0 pcs. '
          'Penjualan lama tetap di stok Donat.');
      expect(move(m, 'Saltbread Original', 'Donat Klasik')!.stockNote,
          'Setelah dipindah, rasa ini memakai stok Donat.');
      await shop.produce({'Saltbread Original': 4});
      levels = await shop.stock.levels('2026-12-19');
      final leftover = move(m, 'Saltbread Original', 'Donat Klasik')!;
      expect(leftover.ownStock, 4);
      expect(leftover.stockNote, contains('Sisa 4 pcs di stok lamanya'));

      for (final name in ['Vanila', 'Coklat']) {
        await sellFlavor('Bomboloni Classic $name', false);
      }
      final last = await menu();
      expect(
          move(last, 'Bomboloni Classic Strawberry', 'Donat Klasik')!
              .hiddenBundles,
          [
            'Paket 3 Bomboloni Classic',
            'Paket Mix Bomboloni',
            'Paket Klasik + Bomboloni Classic',
            'Paket Topping + Bomboloni Classic',
          ]);
      // Yang dipindah sendiri sudah tidak dijual, jadi tidak ada akibatnya.
      expect(move(last, 'Bomboloni Classic Vanila', 'Donat Klasik')!
          .hiddenBundles, isEmpty);
    });
  });

  group('Pindah rasa antara menu lain dan Donat', () {
    /// Setiap rasa punya tepat satu stok terpakai, dan stok milik rasa selalu
    /// bernama sama dengan labelnya.
    Future<void> expectStockRules() async {
      final m = await menu();
      final names = {
        for (final i in await db.select(db.stockItems).get()) i.id: i.name,
      };
      for (final s in m.singles) {
        for (final f in s.flavors) {
          final used = m.catalog.stockItemOf[f.id];
          expect(used, s.category.stockItemId ?? menuId('stock', f.id));
          expect(names, contains(used));
          if (f.stockItemId case final own?) {
            expect(names[own], s.labelOf(f));
          }
        }
        if (s.category.stockItemId case final shared?) {
          expect(names[shared], s.category.name);
        }
      }
    }

    test('dua arah: stok lama tetap, dan dipakai lagi saat kembali', () async {
      await shop.produce({'Donat': 10});
      await shop.addSaltbread(stock: 6);
      await shop.sell([shop.single('Saltbread Original', 2)]);
      final own = shop.flavors['Saltbread Original']!.stockItemId!;

      await edit('Saltbread Original', to: 'Donat Klasik', name: 'Asin');
      await expectStockRules();
      await shop.readMenu();
      await shop.sell([shop.single('Klasik Asin', 3)]);
      expect((await shop.level('Donat')).available, 7);
      var levels = await shop.stock.levels('2026-12-19');
      final left = levels[own]!;
      expect((left.name, left.available, left.isRetired, left.onSale),
          ('Klasik Asin', 4, true, false));
      final last = stockSections(levels.values).last;
      expect((last.title, last.levels.single.stockItemId),
          ('Sisa dari rasa yang sudah pindah', own));

      // Sisanya ikut dihitung sampai 0, atau dibuang.
      final shift = (await shop.shifts.watchOpenShift().first)!.shift;
      expect((await shop.shifts.stockItemsToCount(shift.id)).map((i) => i.name),
          ['Donat', 'Klasik Asin']);
      await shop.discard({'Klasik Asin': 1});

      await edit('Klasik Asin', to: 'Saltbread');
      await expectStockRules();
      await shop.readMenu();
      await shop.sell([shop.single('Saltbread Asin', 3)]);
      levels = await shop.stock.levels('2026-12-19');
      expect((levels[own]!.available, levels[own]!.isRetired), (0, false));
      expect((await shop.level('Donat')).available, 7);
    });

    test('Donat ke menu lain, lalu antar menu lain membawa stoknya', () async {
      await shop.produce({'Donat': 10});
      await shop.addSaltbread();
      await shop.sell([shop.single('Topping Oreo', 2)]);
      await edit('Topping Oreo', to: 'Saltbread');
      await expectStockRules();
      await shop.readMenu();
      expect((await shop.level('Donat')).available, 8);
      await expectLater(shop.sell([shop.single('Saltbread Oreo', 1)]),
          throwsApp('Stok Saltbread Oreo tinggal 0'));
      await shop.produce({'Saltbread Oreo': 5});

      await shop.menu.addCategory(actor: shop.owner, name: 'Kue');
      await shop.readMenu();
      final move = (await menu()).moveOf(
          flavorId: flavor('Saltbread Oreo'),
          toId: product('Kue'),
          levels: await shop.stock.levels('2026-12-19'))!;
      expect((move.changesStock, move.stockNote), (false, null));
      await edit('Saltbread Oreo', to: 'Kue');
      await expectStockRules();
      await shop.readMenu();
      expect((await shop.level('Kue Oreo')).available, 5);
      await shop.sell([shop.single('Kue Oreo', 5)]);
    });

    test('ganti nama rasa, sub kategori, dan kategori ikut ke nama stok',
        () async {
      await shop.addSaltbread(stock: 3);
      final id = shop.flavors['Saltbread Original']!.stockItemId!;
      final category = shop.products['Saltbread']!.categoryId!;
      Future<String> name() async =>
          (await shop.stock.levels('2026-12-19'))[id]!.name;
      await rename('Saltbread Original', 'Polos');
      expect(await name(), 'Saltbread Polos');
      await renameCategory(category, 'Roti');
      expect(await name(), 'Roti Polos');
      await addSub(category, 'Manis');
      await renameSub('Saltbread', 'Asin');
      expect(await name(), 'Roti Asin Polos');
      await expectStockRules();
      expect((await shop.stock.levels('2026-12-19'))[id]!.available, 3);
    });
  });

  group('Bentuk gambar', () {
    Future<void> update(String id, String name, FlavorShape shape) =>
        shop.menu.updateCategory(
            actor: shop.owner, categoryId: id, name: name, shape: shape);
    Future<Category> category(String id) async => (await menu())
        .categories
        .firstWhere((c) => c.category.id == id)
        .category;

    test('menu awal, menu baru, dan stoknya', () async {
      expect((await menu()).categories.map((c) => c.shape),
          [FlavorShape.donut, FlavorShape.filled]);
      final bread = await shop.menu.addCategory(
          actor: shop.owner, name: 'Roti', shape: FlavorShape.bread);
      await shop.readMenu();
      await addFlavor('Roti', 'Polos');
      await shop.readMenu();
      expect(shop.singles['Roti']!.shape, FlavorShape.bread);
      expect((await shop.level('Donat')).shape, FlavorShape.donut);
      expect((await shop.level('Roti Polos')).shape, FlavorShape.bread);
      final audit = (await shop.audit('add_category')).single;
      expect(jsonDecode(audit.detail!)['new'],
          {'name': 'Roti', 'shape': 'bread'});

      // Tanpa pilihan, dan nilai dari versi aplikasi yang lebih baru.
      await shop.addSaltbread();
      expect(shop.singles['Saltbread']!.shape, FlavorShape.other);
      await (db.update(db.categories)
            ..where((t) => t.id.equals(bread.categoryId!)))
          .write(const CategoriesCompanion(shape: Value('pretzel')));
      await shop.readMenu();
      expect(shop.singles['Roti']!.shape, FlavorShape.other);
      expect((await shop.level('Roti Polos')).shape, FlavorShape.other);
      // Menyimpan form tanpa mengganti bentuk tidak menimpanya.
      await update(bread.categoryId!, 'Roti', FlavorShape.other);
      expect((await category(bread.categoryId!)).shape, 'pretzel');
    });

    test('bentuk saja: satu catatan, keranjang dan nama tidak terganggu',
        () async {
      await shop.produce({'Donat': 5});
      final cart = shop.cart([shop.single('Topping Oreo', 1)]);
      final before = await dump();
      await update(donat, 'Donat', FlavorShape.donut);
      expect(await dump(), before);

      // Nama lama yang tidak lolos aturan sekarang tidak menghalangi.
      final long = 'x' * (maxNameLength + 1);
      await (db.update(db.categories)..where((t) => t.id.equals(donat)))
          .write(CategoriesCompanion(name: Value(long)));
      shop.now += 5000;
      await update(donat, long, FlavorShape.cake);
      final saved = await category(donat);
      expect((saved.name, saved.shape, saved.updatedAt),
          (long, 'cake', shop.now));
      final audit = (await shop.audit('change_shape')).single;
      expect((audit.userId, audit.entityId), (shop.owner.id, donat));
      expect(jsonDecode(audit.detail!), {
        'name': long,
        'old': {'shape': 'donut'},
        'new': {'shape': 'cake'},
      });
      expect(await shop.audit('rename'), isEmpty);
      expect((await menu()).catalog.problemsOf(cart), isEmpty);
      await shop.sales.checkout(
          cashier: shop.sari, cart: cart, payment: const PaymentInput.qris());
    });

    test('nama dan bentuk tersimpan bersama atau tidak sama sekali', () async {
      await shop.addSaltbread();
      final id = shop.products['Saltbread']!.categoryId!;
      final before = await dump();
      for (final name in ['Bomboloni', ' ']) {
        await expectLater(
            update(id, name, FlavorShape.bread), throwsApp('Nama'));
      }
      expect(await dump(), before);
      // Bentuk yang gagal membatalkan namanya juga.
      await db.customStatement('CREATE TRIGGER gagal BEFORE UPDATE OF shape '
          "ON categories BEGIN SELECT RAISE(ABORT, 'gagal'); END");
      await expectLater(
          update(id, 'Shio pan', FlavorShape.bread), throwsA(anything));
      expect(await dump(), before);
      await db.customStatement('DROP TRIGGER gagal');

      await update(id, ' Shio  pan ', FlavorShape.bread);
      await shop.readMenu();
      final single = shop.singles['Shio pan']!;
      expect((single.name, single.category.name, single.shape),
          ('Shio pan', 'Shio pan', FlavorShape.bread));
      expect((await shop.level('Shio pan Original')).name, 'Shio pan Original');
      final audit = (await shop.audit('change_shape')).single;
      expect(jsonDecode(audit.detail!)['name'], 'Shio pan');
    });
  });

  group('Ganti nama', () {
    test('kategori dan sub kategori: tab, paket, stok, dan catatan', () async {
      await shop.produce({'Donat': 20, 'Bomboloni': 10});
      await shop.sell([shop.single('Topping Oreo', 1)]);
      shop.now += 5000;
      await renameCategory(donat, 'Donut');
      await renameCategory(bomboloni, 'Bola');
      await renameSub('Donat Topping', 'Tabur');
      await shop.readMenu();
      final m = await menu();
      expect(m.forSale.tabs.map((t) => (t.label, t.showTitles)),
          [('Klasik', false), ('Tabur', false), ('Bola', true)]);
      expect(m.forSale.bundles, hasLength(12));
      expect(m.bundles.first.product.name, 'Paket 3 Klasik');
      expect(shop.singles.keys,
          ['Donut Klasik', 'Donut Tabur', 'Bola Classic', 'Bola Premium']);

      final id = await shop.sell([
        shop.single('Tabur Oreo', 1),
        shop.bundle('Paket Topping + Bomboloni Classic',
            {'Tabur Keju': 3, 'Bola Classic Vanila': 3}),
      ]);
      final items = (await shop.sales.receiptOf(id, viewer: shop.sari)).items;
      expect(items.first.item.productName, 'Donut Tabur');
      expect(items.expand((i) => i.flavors).map((f) => f.flavorName),
          ['Tabur Oreo', 'Tabur Keju', 'Bola Classic Vanila']);

      final report = await shop.reports
          .daily(actor: shop.owner, businessDate: '2026-12-19');
      expect(report.stock.map((s) => (s.name, s.level.available)),
          [('Donut', 15), ('Bola', 7)]);
      expect(report.products.map((p) => p.name), [
        'Donat Topping',
        'Donut Tabur',
        'Paket Topping + Bomboloni Classic',
      ]);
      await expectLater(shop.sell([shop.single('Tabur Oreo', 16)]),
          throwsApp('Stok Donut tinggal 15'));

      final audit = await shop.audit('rename');
      expect(audit.map((a) => a.entity), [
        'categories',
        'stock_items',
        'categories',
        'stock_items',
        'products',
      ]);
      expect(jsonDecode(audit.first.detail!), {
        'name': 'Donut',
        'old': {'name': 'Donat'},
        'new': {'name': 'Donut'},
      });
      for (final row in [
        ...await db.select(db.stockItems).get(),
      ]) {
        expect(row.updatedAt, shop.now);
      }
    });

    test('menu lain tunggal berganti dari sisi mana pun', () async {
      await shop.addSaltbread();
      final id = shop.products['Saltbread']!.categoryId!;
      Future<(String, List<String>)> names() async {
        await shop.readMenu();
        final c = (await menu()).categories.last;
        return (c.category.name, [for (final s in c.singles) s.name]);
      }

      await renameCategory(id, 'Roti asin');
      var (category, singles) = await names();
      expect((category, singles.single), ('Roti asin', 'Roti asin'));
      await renameSub('Roti asin', 'Shio pan');
      (category, singles) = await names();
      expect((category, singles.single), ('Shio pan', 'Shio pan'));
      expect(shop.flavors.keys.last, 'Shio pan Original');
      expect(await tabs(), contains('Shio pan'));

      // Dengan dua sub kategori, masing-masing berganti sendiri.
      await addSub(id, 'Manis');
      await renameCategory(id, 'Roti');
      (category, singles) = await names();
      expect(category, 'Roti');
      expect(singles, ['Shio pan', 'Manis']);
      expect(shop.singles.keys, containsAll(['Roti Shio pan', 'Roti Manis']));
      // Bisa dikembalikan.
      await renameCategory(id, 'Shio pan');
      expect((await names()).$1, 'Shio pan');
    });

    test('nama kembar ditolak, tanpa perubahan', () async {
      await shop.addSaltbread();
      await shop.menu.addCategory(actor: shop.owner, name: 'Donat Isi');
      await shop.readMenu();
      final saltbread = shop.products['Saltbread']!.categoryId!;
      final before = await dump();
      for (final name in [
        'bomboloni', 'Topping', 'Donat topping', 'Paket', 'Paket 3 Klasik',
      ]) {
        await expectLater(
            renameCategory(saltbread, name), throwsApp('sudah dipakai'),
            reason: name);
      }
      for (final name in [
        'klasik',
        'Donat Klasik',
        'Donat',
        'Saltbread',
        // Nama lengkapnya menjadi "Donat Isi".
        'Isi',
      ]) {
        await expectLater(
            renameSub('Donat Topping', name), throwsApp('sudah dipakai'),
            reason: name);
      }
      for (final name in ['', 'x' * 41]) {
        await expectLater(renameCategory(donat, name), throwsApp('Nama'));
        await expectLater(renameSub('Donat Topping', name), throwsApp('Nama'));
      }
      expect(await dump(), before);

      // Nama lengkap sub kategorinya yang menjadi kembar.
      await addSub(saltbread, 'Topping');
      await expectLater(renameCategory(saltbread, 'Donat'),
          throwsApp('sudah dipakai'));
      // Label rasanya yang menjadi kembar.
      await addFlavor('Donat Klasik', 'Vanila');
      await addFlavor('Donat Klasik', 'Polos Vanila');
      await expectLater(
          renameSub('Donat Klasik', 'Polos'), throwsApp('sudah dipakai'));

      // Mengubah huruf besar saja boleh, juga nama yang sama di tempat lain.
      await renameCategory(donat, 'DONAT');
      await renameSub('Donat Topping', 'topping');
      await renameSub('Bomboloni Classic', 'Topping');
    });

    test('kembar dengan yang berhenti dijual: disarankan jual lagi', () async {
      await sellSub('Donat Klasik', false);
      await expectLater(
          renameSub('Donat Topping', 'Klasik'), throwsApp('Jual lagi'));
    });
  });

  group('Berhenti jual', () {
    test('rasa hilang dari kasir tapi ada di riwayat dan layar kelola',
        () async {
      await shop.produce({'Donat': 10});
      final id = await shop.sell([shop.single('Topping Oreo', 1)]);
      await sellFlavor('Topping Oreo', false);

      bool has(Iterable<SingleWithFlavors> singles) => singles
          .expand((s) => s.flavors)
          .any((f) => f.id == flavor('Topping Oreo'));
      final m = await menu();
      expect(has(m.forSale.singles), isFalse);
      expect(has(m.categories.expand((c) => c.singles)), isTrue);
      await expectLater(shop.sell([shop.single('Topping Oreo', 1)]),
          throwsApp('Topping Oreo sudah tidak dijual. Hapus'));
      await expectLater(
          shop.sell([
            shop.bundle('Paket 3 Topping', {'Topping Keju': 2, 'Topping Oreo': 1})
          ]),
          throwsApp('Topping Oreo di Paket 3 Topping sudah tidak dijual'));

      final receipt = await shop.sales.receiptOf(id, viewer: shop.sari);
      expect(receipt.items.single.flavors.single.flavorName, 'Topping Oreo');
      final report =
          await shop.reports.daily(actor: shop.owner, businessDate: '2026-12-19');
      expect(report.flavors.single.name, 'Topping Oreo');
      await sellFlavor('Topping Oreo', true);
      await shop.sell([shop.single('Topping Oreo', 1)]);
    });

    test('kategori dan sub kategori: status di bawahnya tetap', () async {
      await shop.produce({'Donat': 10, 'Bomboloni': 10});
      await sellFlavor('Topping Oreo', false);
      await sellSub('Donat Klasik', false);
      expect(await tabs(), ['Topping', 'Bomboloni']);
      await expectLater(shop.sell([shop.single('Klasik Original', 1)]),
          throwsApp('tidak dijual'));

      await sellCategory(donat, false);
      expect(await tabs(), ['Bomboloni']);
      // Semua paket yang memakai Donat ikut hilang.
      expect((await menu()).forSale.bundles.map((b) => b.product.name), [
        'Paket 3 Bomboloni Classic',
        'Paket 3 Bomboloni Premium',
        'Paket Mix Bomboloni',
      ]);
      await expectLater(shop.sell([shop.single('Topping Keju', 1)]),
          throwsApp('tidak dijual'));
      await expectLater(
          shop.sell([
            shop.bundle('Paket 3 Topping', {'Topping Keju': 3})
          ]),
          throwsApp('Paket 3 Topping sudah tidak dijual'));

      await sellCategory(donat, true);
      expect(await tabs(), ['Topping', 'Bomboloni']);
      expect((await menu()).catalog.flavors[flavor('Topping Oreo')]!.onSale,
          isFalse);
    });

    test('sub kategori tanpa rasa aktif hilang beserta paketnya', () async {
      for (final name in ['Vanila', 'Coklat', 'Strawberry']) {
        await sellFlavor('Bomboloni Classic $name', false);
      }
      final sale = (await menu()).forSale;
      expect(sale.tabs.last.singles.map((s) => s.name), ['Premium']);
      expect(sale.bundles, hasLength(8));
    });
  });

  group('Harga paket', () {
    Future<BundleWithItems> bundle(String name) async =>
        (await menu()).bundles.firstWhere((b) => b.product.name == name);
    // formatRupiah memakai spasi yang tidak bisa dipotong.
    String plain(String? text) => text!.replaceAll('\u00A0', ' ');

    test('tetap saat harga satuan berubah; peringatan menyesuaikan', () async {
      final mix = await bundle('Paket Mix Donat');
      expect(mix.singles, (min: 45000, max: 45000));
      expect(plain(mix.priceCheck().singlesLabel), 'Beli satuan Rp 45.000');
      expect(plain(mix.priceCheck().label), 'Hemat Rp 5.000');
      expect(mix.priceCheck().isWarning, isFalse);

      await setPrice('Donat Topping', 7000);
      final after = await bundle('Paket Mix Donat');
      expect(after.product, mix.product);
      expect(plain(after.priceCheck().label), 'Lebih mahal Rp 1.000');
      expect(after.priceCheck().isWarning, isTrue);
    });

    test('harga yang sedang diketik dibandingkan; lebih mahal tetap tersimpan',
        () async {
      final b = await bundle('Paket 3 Topping');
      expect(b.priceCheck(27000).label, 'Sama dengan beli satuan');
      expect(b.priceCheck(27000).deal, BundleDeal.same);
      expect(plain(b.priceCheck(30000).label), 'Lebih mahal Rp 3.000');
      await setBundlePrice('Paket 3 Topping', 30000);
      expect((await bundle('Paket 3 Topping')).priceCheck().isWarning, isTrue);
    });
  });

  group('Pembanding paket', () {
    Future<BundleWithItems> bundle(String name) async =>
        (await menu()).bundles.firstWhere((b) => b.product.name == name);
    String plain(String? text) => text!.replaceAll('\u00A0', ' ');

    test('rentang harga memakai rasa termurah yang masih dijual', () async {
      await edit('Topping Pistacio', price: 13000);
      await edit('Topping Kacang', price: 7000);
      var mix = await bundle('Paket Mix Donat');
      expect(mix.singles, (min: 39000, max: 57000));
      expect(plain(mix.priceCheck().singlesLabel),
          'Beli satuan Rp 39.000 sampai Rp 57.000');
      expect(plain(mix.priceCheck().label),
          'Lebih mahal Rp 1.000 dari rasa termurah');
      expect(mix.priceCheck().isWarning, isTrue);
      expect(plain(mix.priceCheck(38000).label),
          'Hemat Rp 1.000 dari rasa termurah');
      expect(mix.priceCheck(39000).label,
          'Sama dengan beli satuan rasa termurah');
      expect(mix.priceCheck(39000).isWarning, isFalse);

      await sellFlavor('Topping Kacang', false);
      mix = await bundle('Paket Mix Donat');
      expect(mix.singles, (min: 45000, max: 57000));
      expect(mix.priceCheck().isWarning, isFalse);
    });

    test('isi tanpa rasa aktif: tanpa pembanding dan tidak dijual', () async {
      for (final name in ['Vanila', 'Coklat', 'Strawberry']) {
        await sellFlavor('Bomboloni Classic $name', false);
      }
      final mix = await bundle('Paket Mix Bomboloni');
      final check = mix.priceCheck();
      expect((mix.onSale, check.singles, check.deal, check.label),
          (false, null, null, null));
      expect(check.isWarning, isFalse);
      expect(check.singlesLabel, contains('Belum ada pembanding'));
    });
  });

  group('Keranjang', () {
    late ProviderContainer container;
    setUp(() async {
      await shop.produce({'Donat': 20});
      container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => shop.now),
      ]);
      addTearDown(container.dispose);
      container.read(sessionProvider.notifier).start(shop.sari);
      container.listen(cartProblemsProvider, (_, __) {});
      container.listen(cartOutdatedProvider, (_, __) {});
      container.listen(menuProvider, (_, __) {});
      await container.read(todayStockProvider.future);
      await container.read(soldOutFlavorsProvider.future);
      await container.read(fullMenuProvider.future);
      await container.read(cartProvider.future);
    });

    CartNotifier notifier() => container.read(cartProvider.notifier);
    Cart cart() => container.read(cartProvider).requireValue;
    List<String> problems() => container.read(cartProblemsProvider);
    Future<void> settle() => pumpEventQueue(times: 100);

    Future<void> fill() async {
      await notifier().addSingle(
          shop.singles['Donat Topping']!, shop.flavors['Topping Oreo']!,
          qty: 2);
      final paket = shop.products['Paket 3 Topping']!;
      await notifier().saveBundle(
          paket,
          BundleSelection(
              needs: {product('Donat Topping'): 3},
              flavors: [shop.pick('Topping Keju', 3)]));
      await notifier().setNote('Kak Ayu');
    }

    test('harga satuan dan paket lama ditolak, lalu bisa dibayar', () async {
      await fill();
      expect(problems(), isEmpty);
      expect(container.read(cartOutdatedProvider), isFalse);

      await setPrice('Donat Topping', 9500);
      await setBundlePrice('Paket 3 Topping', 26000);
      await rename('Topping Oreo', 'Biskuit');
      await settle();
      expect(problems(), [
        contains('Harga Topping Biskuit berubah'),
        contains('Harga Paket 3 Topping berubah'),
      ]);
      expect(container.read(cartOutdatedProvider), isTrue);
      const qris = PaymentInput.qris();
      await expectLater(notifier().checkout(qris), throwsApp(problems().last));
      expect(await db.select(db.sales).get(), isEmpty);

      final before = cart();
      await notifier().updateToMenu();
      await settle();
      expect(problems(), isEmpty);
      expect(container.read(cartOutdatedProvider), isFalse);
      expect((cart().id, cart().note, cart().total),
          (before.id, 'Kak Ayu', 2 * 9500 + 26000));
      expect(cart().lines.map((l) => l.id), before.lines.map((l) => l.id));
      expect(cart().flavorTotals, before.flavorTotals);
      expect(cart().lines.first.title, 'Topping Biskuit');
      expect((await shop.settings.cartDraft())!.encode(), cart().encode());

      final id = await notifier().checkout(qris);
      expect((await shop.sales.receiptOf(id, viewer: shop.sari)).sale.total,
          45000);
    });

    test('yang berhenti dijual tetap harus dihapus sendiri', () async {
      await fill();
      await setPrice('Donat Topping', 9500);
      await sellFlavor('Topping Oreo', false);
      await notifier().updateToMenu();
      await settle();
      expect(problems(),
          ['Topping Oreo sudah tidak dijual. Hapus dari pesanan.']);
      expect(cart().lines, hasLength(2));
      await notifier().removeLine(cart().lines.first.id);
      expect(problems(), isEmpty);
      await notifier().checkout(const PaymentInput.qris());
    });

    test('rasa pindah: satuan diperbarui, isi paket harus diganti', () async {
      await fill();
      await edit('Topping Oreo', to: 'Bomboloni Classic');
      await edit('Topping Keju', to: 'Donat Klasik');
      await settle();
      expect(problems(), [
        'Topping Oreo sudah pindah ke Bomboloni Classic. '
            'Perbarui pesanan dulu.',
        'Topping Keju di Paket 3 Topping sudah pindah ke Donat Klasik. '
            'Ganti rasanya.',
        // Langsung dihitung ke stok barunya.
        'Stok Bomboloni tinggal 0, pesanan ini butuh 2.',
      ]);
      expect(container.read(cartOutdatedProvider), isTrue);
      const qris = PaymentInput.qris();
      await expectLater(notifier().checkout(qris), throwsApp('sudah pindah'));

      await notifier().updateToMenu();
      await settle();
      expect(container.read(cartOutdatedProvider), isFalse);
      final line = cart().lines.first;
      expect((line.productId, line.productName, line.title, line.qty),
          (product('Bomboloni Classic'), 'Bomboloni Classic',
              'Bomboloni Classic Oreo', 2));
      expect(problems(), [
        contains('Ganti rasanya'),
        'Stok Bomboloni tinggal 0, pesanan ini butuh 2.',
      ]);
      await shop.produce({'Bomboloni': 2});

      // Paket bisa disunting: pilihan yang tidak sah lagi dibuang.
      final paket = (await menu()).bundles[1];
      final bundleLine = cart().lines.last;
      var selection = paket.selectionFrom(bundleLine);
      expect((selection.flavors.length, selection.isComplete), (0, false));
      expect(paket.selectionFrom(null).needs, paket.needs);
      selection = BundleSelection(
          needs: paket.needs, flavors: [shop.pick('Topping Kacang', 3)]);
      expect(paket
          .selectionFrom(shop.bundle('Paket 3 Topping', {'Topping Kacang': 3}))
          .isComplete, isTrue);
      await notifier()
          .saveBundle(paket.product, selection, lineId: bundleLine.id);
      await settle();
      expect(problems(), isEmpty);
      await notifier().checkout(qris);
      expect((await shop.level('Bomboloni')).available, 0);
      expect((await shop.level('Donat')).available, 17);
    });

    test('ganti nama saja tidak menghalangi bayar', () async {
      await fill();
      await renameCategory(donat, 'Donut');
      await renameSub('Donat Topping', 'Tabur');
      await rename('Topping Oreo', 'Biskuit');
      await settle();
      expect(problems(), isEmpty);
      expect(container.read(cartOutdatedProvider), isFalse);
      final id = await notifier().checkout(const PaymentInput.qris());
      final item =
          (await shop.sales.receiptOf(id, viewer: shop.sari)).items.first;
      expect((item.item.productName, item.flavors.single.flavorName),
          ('Donut Tabur', 'Tabur Biskuit'));
    });

    test('menu kasir berubah sendiri', () async {
      List<String> labels() => [
            for (final t in container.read(menuProvider).requireValue.tabs)
              t.label,
          ];
      await shop.addSaltbread();
      await settle();
      expect(labels(), ['Klasik', 'Topping', 'Bomboloni', 'Saltbread']);

      final bread = flavor('Saltbread Original');
      await shop.produce({'Saltbread Original': 5});
      await settle();
      await notifier().addSingle(shop.singles['Saltbread']!,
          shop.flavors['Saltbread Original']!, qty: 2);
      final stock = container.read(availabilityProvider(null))!;
      expect((stock.leftFor(bread), stock.levelOf(bread)!.isShared), (3, false));
      expect(stock.sharedLevels.map((l) => l.name), ['Donat', 'Bomboloni']);
      await expectLater(
          notifier().setSingleQty(shop.singles['Saltbread']!,
              shop.flavors['Saltbread Original']!, 6),
          throwsApp('Stok Saltbread Original tinggal 5'));

      await sellSub('Saltbread', false);
      await settle();
      expect(labels(), ['Klasik', 'Topping', 'Bomboloni']);
      expect(problems(), [contains('Saltbread Original sudah tidak dijual')]);
    });
  });
}
