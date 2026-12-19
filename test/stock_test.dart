import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/data/app_database.dart';

import 'helpers.dart';

void main() {
  late TestShop shop;

  setUp(() async {
    shop = await TestShop.open();
    await shop.shifts.openShift(user: shop.sari, openingCash: 0);
  });
  tearDown(() => shop.db.close());

  test('tanpa produksi semua rasa 0', () async {
    final levels = await shop.stock.levels('2026-12-19');
    expect(levels, hasLength(21));
    expect(levels.values.every((l) => l.available == 0), isTrue);
    expect(await shop.stock.hasProductionToday(), isFalse);
  });

  test('produksi ditambahkan sebagai entri baru', () async {
    await shop.produce({'Topping Oreo': 10, 'Topping Keju': 0});
    await shop.produce({'Topping Oreo': 5});
    expect((await shop.level('Topping Oreo')).produced, 15);
    expect(await shop.db.select(shop.db.stockDays).get(), hasLength(2));
    expect(await shop.stock.hasProductionToday(), isTrue);
  });

  test('sisa akhir hari saja tidak dihitung sebagai produksi', () async {
    await shop.db.into(shop.db.stockDays).insert(StockDaysCompanion.insert(
          id: 'sisa',
          flavorId: shop.flavors['Topping Oreo']!.id,
          businessDate: '2026-12-19',
          leftoverQty: const Value(2),
          deviceId: 'tes',
          createdAt: shop.now,
        ));
    expect(await shop.stock.hasProductionToday(), isFalse);
  });

  test('koreksi minus sampai 0 boleh, lebih dari itu ditolak', () async {
    await shop.produce({'Topping Oreo': 10});
    await shop.sell([shop.single('Topping Oreo', 4)]);
    await expectLater(shop.produce({'Topping Oreo': -7}),
        throwsApp('Topping Oreo terlalu besar: sisa stok hanya 6'));
    await shop.produce({'Topping Oreo': -6});
    expect((await shop.level('Topping Oreo')).available, 0);
  });

  test('satu rasa ditolak berarti semua batal, termasuk catatan audit', () async {
    await expectLater(
        shop.produce({'Topping Keju': 5, 'Topping Oreo': -1}), throwsApp());
    expect(await shop.db.select(shop.db.stockDays).get(), isEmpty);
    final audit = await shop.db.select(shop.db.auditLog).get();
    expect(audit.where((a) => a.action == 'add_production'), isEmpty);
  });

  test('isian kosong dan rasa tak dikenal ditolak', () async {
    await expectLater(shop.produce({}), throwsApp());
    await expectLater(shop.produce({'Topping Oreo': 0}), throwsApp());
    await expectLater(
        shop.stock.addProduction(actor: shop.owner, changes: {'x': 1}),
        throwsApp());
  });

  test('stok tiap hari terpisah, berganti tengah malam WIB', () async {
    await shop.produce({'Topping Oreo': 10});
    await shop.sell([shop.single('Topping Oreo', 3)]);
    // 23.59 WIB masih hari yang sama, satu menit kemudian hari baru.
    shop.now = DateTime.utc(2026, 12, 19, 16, 59).millisecondsSinceEpoch;
    expect(await shop.stock.hasProductionToday(), isTrue);
    shop.now += 60000;
    expect(await shop.stock.hasProductionToday(), isFalse);
    await expectLater(
        shop.sell([shop.single('Topping Oreo', 1)]), throwsApp('Topping Oreo'));
    await shop.produce({'Topping Oreo': 2});

    final id = shop.flavors['Topping Oreo']!.id;
    expect((await shop.stock.levels('2026-12-20'))[id]!.available, 2);
    expect((await shop.stock.levels('2026-12-19'))[id]!.available, 7);
  });

  test('transaksi yang divoid mengembalikan stok', () async {
    await shop.produce({'Topping Oreo': 3});
    final id = await shop.sell([shop.single('Topping Oreo', 3)]);
    expect((await shop.level('Topping Oreo')).available, 0);
    await (shop.db.update(shop.db.sales)..where((t) => t.id.equals(id)))
        .write(const SalesCompanion(status: Value('voided')));
    expect((await shop.level('Topping Oreo')).available, 3);
    await shop.sell([shop.single('Topping Oreo', 3)]);
  });

  test('watchLevels ikut berubah setelah penjualan', () async {
    await shop.produce({'Topping Oreo': 3});
    final id = shop.flavors['Topping Oreo']!.id;
    final values = shop.stock
        .watchLevels('2026-12-19')
        .map((levels) => levels[id]!.available);
    final check = expectLater(values, emitsInOrder([3, 1]));
    await pumpEventQueue();
    await shop.sell([shop.single('Topping Oreo', 2)]);
    await check;
  });
}
