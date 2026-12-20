import 'dart:convert';

import 'package:drift/drift.dart' show TableInfo;
import 'package:excel_community/excel_community.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/ids.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/export/report_excel.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/domain/cart.dart';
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

  Future<Product> addSub(String category, String name, [int price = 8000]) =>
      shop.menu.addSubcategory(
          actor: shop.owner, categoryId: category, name: name, price: price);
  Future<Flavor> addFlavor(String subcategory, String name) =>
      shop.menu.addFlavor(
          actor: shop.owner,
          subcategoryId: product(subcategory),
          name: name,
          color: blue);
  Future<void> rename(String label, String name) => shop.menu.updateFlavor(
      actor: shop.owner, flavorId: flavor(label), name: name, color: blue);
  Future<void> setPrice(String name, int price) =>
      shop.menu.setSubcategoryPrice(
          actor: shop.owner, subcategoryId: product(name), price: price);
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
          () => m.addCategory(actor: actor, name: 'Saltbread', price: 1),
          () => m.addSubcategory(
              actor: actor, categoryId: donat, name: 'Isi', price: 1),
          () => m.addFlavor(
              actor: actor,
              subcategoryId: product('Donat Topping'),
              name: 'Baru',
              color: blue),
          () => m.updateFlavor(
              actor: actor,
              flavorId: flavor('Topping Oreo'),
              name: 'Baru',
              color: blue),
          () => m.setSubcategoryPrice(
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
      // Awalan kategori yang ikut diketik tidak digandakan.
      final added = await addSub(donat, 'donat Isi');
      expect((added.name, added.price), ('Donat Isi', 8000));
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

    test('menu lain terjual saat stok 0, dengan satu tab per menu', () async {
      await shop.addSaltbread();
      final cake = await shop.menu
          .addCategory(actor: shop.owner, name: 'Cheese Cake', price: 35000);
      await shop.readMenu();
      await addFlavor('Cheese Cake', 'Blueberry');
      await shop.readMenu();
      expect(await tabs(),
          ['Klasik', 'Topping', 'Bomboloni', 'Saltbread', 'Cheese Cake']);
      final tab = (await menu()).forSale.tabs.last;
      expect((tab.id, tab.showTitles), (cake.categoryId, false));
      expect(tab.singles.single.name, 'Cheese Cake');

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
          [('Saltbread Original', null), ('Cheese Cake Blueberry', null)]);
      expect((await shop.level('Donat')).sold, 0);

      final report =
          await shop.reports.daily(actor: shop.owner, businessDate: '2026-12-19');
      expect(report.total, 65000);
      expect(report.stock, isEmpty);
      expect(report.products.map((p) => p.name), ['Saltbread', 'Cheese Cake']);

      // Tetap bisa ditandai habis untuk hari ini.
      await shop.markSoldOut('Saltbread Original');
      await expectLater(shop.sell([shop.single('Saltbread Original', 1)]),
          throwsApp('ditandai habis'));
    });

    test('tanpa hitungan stok tetap ada batas wajar', () async {
      await shop.addSaltbread();
      await shop.sell([shop.single('Saltbread Original', maxUntrackedPcs)]);
      await expectLater(
          shop.sell([shop.single('Saltbread Original', maxUntrackedPcs + 1)]),
          throwsApp('Saltbread Original paling banyak 999 pcs'));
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
              actor: shop.owner, flavorId: 'x', name: 'A', color: blue),
          throwsApp('Rasa tidak'));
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
            shop.menu.addCategory(actor: shop.owner, name: name, price: 1000),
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
            shop.menu.addCategory(actor: shop.owner, name: name, price: 1000),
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
            shop.menu
                .addCategory(actor: shop.owner, name: 'Saltbread', price: price),
            throwsApp(message));
        await expectLater(addSub(donat, 'Isi', price), throwsApp(message));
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
            color: 0x123456),
        () => shop.menu.updateFlavor(
            actor: shop.owner,
            flavorId: flavor('Topping Oreo'),
            name: 'Oreo',
            color: 0),
      ]) {
        await expectLater(action(), throwsApp('warna'));
      }
    });

    test('nama pendek dan label rasa', () {
      expect(subcategoryName('Donat', 'Donat Topping'), 'Topping');
      expect(subcategoryName('Bomboloni', 'Bomboloni Classic'), 'Classic');
      expect(subcategoryName('Saltbread', 'Saltbread'), 'Saltbread');
      expect(flavorLabel('Saltbread', 'Original'), 'Saltbread Original');
      expect(flavorLabel('Saltbread', 'Saltbread'), 'Saltbread');
      expect(flavorLabel('Saltbread', 'Saltbread Keju'), 'Saltbread Keju');
      expect(flavorLabel('Donat Klasik', 'Klasika'), 'Klasik Klasika');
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
      for (final name in ['Donat Topping', 'Paket 3 Topping', 'Donat Klasik']) {
        expect(shop.products[name]!.updatedAt, shop.now, reason: name);
      }
      expect(shop.flavors['Topping Oreo Baru']!.updatedAt, shop.now);

      final prices = await shop.audit('change_price');
      expect(prices.map((a) => (a.userId, a.entity, a.entityId)), [
        (shop.owner.id, 'products', product('Donat Topping')),
        (shop.owner.id, 'products', product('Paket 3 Topping')),
      ]);
      expect(prices.map((a) => jsonDecode(a.detail!)), [
        {
          'name': 'Donat Topping',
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
      expect((renamed['old']['name'], renamed['new']['name']),
          ('Oreo', 'Oreo Baru'));
      final stopped =
          jsonDecode((await shop.audit('stop_selling')).single.detail!) as Map;
      expect(stopped['old'], {'is_active': true});
      expect(stopped['new'], {'is_active': false});
    });

    test('tanpa perubahan tidak dicatat', () async {
      final before = await dump();
      await setPrice('Donat Topping', 9000);
      await setBundlePrice('Paket 3 Topping', 25000);
      await sellFlavor('Topping Oreo', true);
      await sellSub('Donat Topping', true);
      await sellCategory(donat, true);
      await shop.menu.updateFlavor(
          actor: shop.owner,
          flavorId: flavor('Topping Oreo'),
          name: ' Oreo ',
          color: shop.flavors['Topping Oreo']!.color);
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
    String plain(String text) => text.replaceAll('\u00A0', ' ');

    test('tetap saat harga satuan berubah; peringatan menyesuaikan', () async {
      final mix = await bundle('Paket Mix Donat');
      expect(mix.singlesTotal, 3 * 6000 + 3 * 9000);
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
      container.listen(cartHasOldPriceProvider, (_, __) {});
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
          shop.products['Donat Topping']!, shop.flavors['Topping Oreo']!,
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
      expect(container.read(cartHasOldPriceProvider), isFalse);

      await setPrice('Donat Topping', 9500);
      await setBundlePrice('Paket 3 Topping', 26000);
      await rename('Topping Oreo', 'Biskuit');
      await settle();
      expect(problems(), [
        contains('Harga Donat Topping berubah'),
        contains('Harga Paket 3 Topping berubah'),
      ]);
      expect(container.read(cartHasOldPriceProvider), isTrue);
      const qris = PaymentInput.qris();
      await expectLater(notifier().checkout(qris), throwsApp(problems().last));
      expect(await db.select(db.sales).get(), isEmpty);

      final before = cart();
      await notifier().updatePrices();
      await settle();
      expect(problems(), isEmpty);
      expect(container.read(cartHasOldPriceProvider), isFalse);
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
      await notifier().updatePrices();
      await settle();
      expect(problems(),
          ['Topping Oreo sudah tidak dijual. Hapus dari pesanan.']);
      expect(cart().lines, hasLength(2));
      await notifier().removeLine(cart().lines.first.id);
      expect(problems(), isEmpty);
      await notifier().checkout(const PaymentInput.qris());
    });

    test('menu kasir berubah sendiri', () async {
      List<String> labels() => [
            for (final t in container.read(menuProvider).requireValue.tabs)
              t.label,
          ];
      await shop.addSaltbread();
      await settle();
      expect(labels(), ['Klasik', 'Topping', 'Bomboloni', 'Saltbread']);

      // Tanpa hitungan stok: bisa ditambah walau tidak ada produksi.
      final bread = product('Saltbread');
      await notifier().addSingle(shop.products['Saltbread']!,
          shop.flavors['Saltbread Original']!, qty: 2);
      final stock = container.read(availabilityProvider(null))!;
      expect((stock.tracksStock(bread), stock.leftFor(bread)), (false, 997));
      expect(stock.tracksStock(product('Donat Topping')), isTrue);
      await expectLater(
          notifier().setSingleQty(shop.products['Saltbread']!,
              shop.flavors['Saltbread Original']!, 1000),
          throwsApp('paling banyak 999'));

      await sellSub('Saltbread', false);
      await settle();
      expect(labels(), ['Klasik', 'Topping', 'Bomboloni']);
      expect(problems(), [contains('Saltbread Original sudah tidak dijual')]);
    });
  });
}
