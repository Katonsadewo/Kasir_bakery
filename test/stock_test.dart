import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/ids.dart';
import 'package:kasir_donat/data/app_database.dart';

import 'helpers.dart';

void main() {
  late TestShop shop;

  setUp(() async {
    shop = await TestShop.open();
    await shop.shifts.openShift(user: shop.sari, openingCash: 0);
  });
  tearDown(() => shop.db.close());

  test('tanpa produksi semua stok induk 0', () async {
    final levels = await shop.stock.levels('2026-12-19');
    expect(levels.values.map((l) => l.name), ['Donat', 'Bomboloni']);
    expect(levels.values.every((l) => l.available == 0), isTrue);
    expect(await shop.stock.hasProductionToday(), isFalse);
  });

  test('produksi ditambahkan sebagai entri baru', () async {
    await shop.produce({'Donat': 10, 'Bomboloni': 0});
    await shop.produce({'Donat': 5});
    expect((await shop.level('Donat')).produced, 15);
    expect(await shop.db.select(shop.db.stockDays).get(), hasLength(2));
    expect(await shop.stock.hasProductionToday(), isTrue);
  });

  test('sisa akhir hari saja tidak dihitung sebagai produksi', () async {
    await shop.db.into(shop.db.stockDays).insert(StockDaysCompanion.insert(
          id: 'sisa',
          stockItemId: menuId('stock', 'Donat'),
          businessDate: '2026-12-19',
          leftoverQty: const Value(2),
          deviceId: 'tes',
          createdAt: shop.now,
        ));
    expect(await shop.stock.hasProductionToday(), isFalse);
  });

  test('koreksi minus sampai 0 boleh, lebih dari itu ditolak', () async {
    await shop.produce({'Donat': 10});
    await shop.sell([shop.single('Topping Oreo', 4)]);
    await expectLater(shop.produce({'Donat': -7}),
        throwsApp('Donat terlalu besar: sisa stok hanya 6'));
    await shop.produce({'Donat': -6});
    expect((await shop.level('Donat')).available, 0);
  });

  test('satu stok ditolak berarti semua batal, termasuk catatan audit', () async {
    await expectLater(
        shop.produce({'Bomboloni': 5, 'Donat': -1}), throwsApp());
    expect(await shop.db.select(shop.db.stockDays).get(), isEmpty);
    final audit = await shop.db.select(shop.db.auditLog).get();
    expect(audit.where((a) => a.action == 'add_production'), isEmpty);
  });

  test('isian kosong dan stok tak dikenal ditolak', () async {
    await expectLater(shop.produce({}), throwsApp());
    await expectLater(shop.produce({'Donat': 0}), throwsApp());
    await expectLater(
        shop.stock.addProduction(actor: shop.owner, changes: {'x': 1}),
        throwsApp());
  });

  test('stok terbawa lewat tengah malam WIB, pergerakan harinya baru',
      () async {
    await shop.produce({'Donat': 10});
    await shop.sell([shop.single('Topping Oreo', 3)]);
    // 23.59 WIB masih hari yang sama, satu menit kemudian hari baru.
    shop.now = DateTime.utc(2026, 12, 19, 16, 59).millisecondsSinceEpoch;
    expect(await shop.stock.hasProductionToday(), isTrue);
    shop.now += 60000;
    expect(await shop.stock.hasProductionToday(), isFalse);
    await shop.produce({'Donat': 2});
    await shop.sell([shop.single('Topping Oreo', 1)]);
    final donat = await shop.level('Donat');
    expect((donat.carried, donat.produced, donat.sold, donat.available),
        (7, 2, 1, 8));
    await expectLater(shop.sell([shop.single('Topping Oreo', 9)]),
        throwsApp('Stok Donat tinggal 8'));
  });

  test('transaksi yang divoid mengembalikan stok', () async {
    await shop.produce({'Donat': 3});
    final id = await shop.sell([shop.single('Topping Oreo', 3)]);
    expect((await shop.level('Donat')).available, 0);
    await (shop.db.update(shop.db.sales)..where((t) => t.id.equals(id)))
        .write(const SalesCompanion(status: Value('voided')));
    expect((await shop.level('Donat')).available, 3);
    await shop.sell([shop.single('Topping Oreo', 3)]);
  });

  test('urutan stok tetap walau hanya satu induk yang diproduksi', () async {
    Future<List<String>> names() async => [
          for (final level in (await shop.stock.levels('2026-12-19')).values)
            level.name,
        ];
    expect(await names(), ['Donat', 'Bomboloni']);
    await shop.produce({'Donat': 3});
    expect(await names(), ['Donat', 'Bomboloni']);
  });

  test('watchLevels ikut berubah setelah penjualan', () async {
    await shop.produce({'Donat': 3});
    final id = menuId('stock', 'Donat');
    final values = shop.stock
        .watchLevels('2026-12-19')
        .map((levels) => levels[id]!.available);
    final check = expectLater(values, emitsInOrder([3, 1]));
    await pumpEventQueue();
    await shop.sell([shop.single('Topping Oreo', 2)]);
    await check;
  });

  test('setiap pcs rasa mengurangi 1 stok induknya, satuan dan isi paket',
      () async {
    await shop.produce({'Donat': 100, 'Bomboloni': 40});
    final id = await shop.sell([
      shop.single('Topping Meses coklat', 10),
      shop.single('Klasik Susu vanila', 5),
      shop.bundle('Paket 6 Topping', {'Topping Oreo': 6}),
      shop.bundle('Paket 6 Topping', {'Topping Keju': 4, 'Topping Lotus': 2}),
      shop.bundle('Paket Mix Donat',
          {'Klasik Original': 3, 'Topping Meses coklat': 3}),
      shop.bundle('Paket Klasik + Bomboloni Classic',
          {'Klasik Gula halus': 3, 'Bomboloni Classic Vanila': 3}),
    ]);
    final donat = await shop.level('Donat');
    final bomboloni = await shop.level('Bomboloni');
    expect((donat.sold, donat.available), (36, 64));
    expect((bomboloni.sold, bomboloni.available), (3, 37));

    // Rasanya tetap tercatat.
    final report = await shop.reports
        .daily(actor: shop.owner, businessDate: '2026-12-19');
    expect({for (final f in report.flavors) f.name: f.qty}, {
      'Klasik Gula halus': 3,
      'Klasik Susu vanila': 5,
      'Klasik Original': 3,
      'Topping Meses coklat': 13,
      'Topping Lotus': 2,
      'Topping Oreo': 6,
      'Topping Keju': 4,
      'Bomboloni Classic Vanila': 3,
    });

    await shop.voidSale(id);
    expect((await shop.level('Donat')).available, 100);
    expect((await shop.level('Bomboloni')).available, 40);
  });

  test('menu pindah stok induk: yang sudah terjual tidak ikut berubah',
      () async {
    await shop.produce({'Donat': 10, 'Bomboloni': 10});
    await shop.sell([shop.single('Topping Oreo', 3)]);
    await (shop.db.update(shop.db.products)
          ..where((t) => t.name.equals('Topping')))
        .write(ProductsCompanion(
            categoryId: Value(menuId('category', 'Bomboloni'))));
    expect((await shop.level('Donat')).available, 7);
    await shop.sell([shop.single('Topping Oreo', 2)]);
    expect((await shop.level('Donat')).available, 7);
    expect((await shop.level('Bomboloni')).available, 8);
  });
}
