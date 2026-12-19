import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/data/repositories/report_repository.dart';
import 'package:kasir_donat/domain/cart.dart';

import 'helpers.dart';

void main() {
  late TestShop shop;
  late AppDatabase db;

  setUp(() async {
    shop = await TestShop.open();
    db = shop.db;
  });
  tearDown(() => db.close());

  Future<DailyReport> report([String date = '2026-12-19']) =>
      shop.reports.daily(actor: shop.owner, businessDate: date);

  int sum(Iterable<int> values) => values.fold(0, (a, b) => a + b);

  test('hari tanpa transaksi = laporan kosong', () async {
    final r = await report();
    expect((r.total, r.saleCount, r.voidedCount, r.voidedTotal), (0, 0, 0, 0));
    expect([r.products, r.flavors, r.methods, r.cashiers, r.voided, r.stock],
        everyElement(isEmpty));
    expect(r.hasOpenShift, isFalse);
  });

  test('total = per metode = per kasir = per produk, void terpisah', () async {
    final budi = await shop.addCashier('Budi', '2222');
    final first = await shop.shifts.openShift(user: shop.sari, openingCash: 0);
    await shop.produce({
      'Klasik Original': 20,
      'Topping Oreo': 20,
      'Topping Keju': 20,
    });
    await shop.sell([
      shop.single('Topping Oreo', 2),
      shop.bundle(
          'Paket Mix Donat', {'Klasik Original': 3, 'Topping Oreo': 3}),
    ], payment: const PaymentInput.cash(100000)); // 18.000 + 40.000
    await shop.sell([shop.single('Klasik Original', 1)]); // 6.000
    final voided = await shop.sell([
      shop.bundle('Paket 3 Topping', {'Topping Keju': 3}),
    ], payment: const PaymentInput.cash(25000));
    await shop.voidSale(voided);
    expect((await report()).hasOpenShift, isTrue);
    await shop.shifts.closeShift(
      actor: shop.sari,
      shiftId: first.id,
      countedCash: 58000,
      leftovers: shop.counts(
          {'Klasik Original': 16, 'Topping Oreo': 14, 'Topping Keju': 20}),
    );
    final second = await shop.shifts.openShift(user: budi, openingCash: 0);
    await shop.sell([
      shop.bundle('Paket Mix Donat', {'Klasik Original': 3, 'Topping Keju': 3}),
    ], cashier: budi); // 40.000

    final r = await report();
    expect(r.total, 104000);
    expect(r.saleCount, 3);
    expect(sum(r.methods.map((m) => m.total)), r.total);
    expect(sum(r.cashiers.map((c) => c.total)), r.total);
    expect(sum(r.products.map((p) => p.total)), r.total);
    expect(sum(r.methods.map((m) => m.count)), r.saleCount);
    expect(sum(r.cashiers.map((c) => c.count)), r.saleCount);

    expect(r.methods.map((m) => (m.method, m.count, m.total)),
        [('cash', 1, 58000), ('qris', 2, 46000)]);
    expect(r.cashiers.map((c) => (c.name, c.count, c.total)),
        [('Budi', 1, 40000), ('Sari', 2, 64000)]);
    expect(r.products.map((p) => (p.name, p.isBundle, p.qty, p.total)), [
      ('Donat Klasik', false, 1, 6000),
      ('Donat Topping', false, 2, 18000),
      ('Paket Mix Donat', true, 2, 80000),
    ]);
    expect(r.flavors.map((f) => (f.name, f.qty)), [
      ('Klasik Original', 7),
      ('Topping Oreo', 5),
      ('Topping Keju', 3),
    ]);

    expect(r.voided.single.sale.id, voided);
    expect(r.voided.single.voidApprovedBy, 'Katon');
    expect((r.voidedCount, r.voidedTotal), (1, 25000));

    expect(
        r.stock.map((s) => (
              s.name,
              s.level.produced,
              s.level.sold,
              s.level.available,
              s.counted,
              s.difference
            )),
        [
          ('Klasik Original', 20, 7, 13, 16, 3),
          ('Topping Oreo', 20, 5, 15, 14, -1),
          ('Topping Keju', 20, 3, 17, 20, 3),
        ]);
    // Sisa dihitung masih dari shift pertama; penandanya shift kedua.
    expect(r.hasOpenShift, isTrue);
    await shop.shifts.closeShift(
      actor: budi,
      shiftId: second.id,
      countedCash: 0,
      leftovers: shop.counts(
          {'Klasik Original': 13, 'Topping Oreo': 15, 'Topping Keju': 17}),
    );
    final done = await report();
    expect(done.hasOpenShift, isFalse);
    expect(done.stock.map((s) => s.difference), everyElement(0));
  });

  test('menurut tanggal transaksi, juga penanda shift terbuka', () async {
    shop.now = wib(19, 20);
    await shop.shifts.openShift(user: shop.sari, openingCash: 0);
    await shop.produce({'Topping Oreo': 5});
    await shop.sell([shop.single('Topping Oreo', 1)]);
    shop.now = wib(20, 0, 10);
    expect((await report('2026-12-20')).hasOpenShift, isFalse);
    await shop.produce({'Topping Oreo': 5});
    await shop.sell([shop.single('Topping Oreo', 2)]);

    expect((await report('2026-12-19')).total, 9000);
    expect((await report('2026-12-20')).total, 18000);
    expect((await report('2026-12-19')).hasOpenShift, isTrue);
    expect((await report('2026-12-20')).hasOpenShift, isTrue);
  });

  test('ganti nama dan nonaktif tidak memecah atau menghilangkan baris',
      () async {
    await shop.shifts.openShift(user: shop.sari, openingCash: 0);
    await shop.produce({'Topping Oreo': 5, 'Topping Keju': 1});
    await shop.sell([shop.single('Topping Oreo', 1)]);
    final oreo = db.update(db.flavors)
      ..where((t) => t.id.equals(shop.flavors['Topping Oreo']!.id));
    await oreo.write(const FlavorsCompanion(name: Value('Oreo Baru')));
    await shop.sell([shop.single('Topping Oreo', 2)]);
    await oreo.write(const FlavorsCompanion(isActive: Value(false)));
    await db.update(db.products).write(
        const ProductsCompanion(isActive: Value(false)));

    final r = await report();
    expect(r.products.map((p) => (p.name, p.qty)), [('Donat Topping', 3)]);
    expect(r.flavors.map((f) => (f.name, f.qty)), [('Topping Oreo Baru', 3)]);
    expect(r.stock.map((s) => (s.name, s.level.available, s.counted)), [
      ('Topping Oreo Baru', 2, null),
      ('Topping Keju', 1, null),
    ]);
  });

  test('hanya owner aktif, diperiksa dari database', () async {
    final rina = await shop.auth.addUser(
        actor: shop.owner, name: 'Rina', role: 'owner', pin: '5678');
    await shop.auth
        .setActive(actor: shop.owner, userId: rina.id, active: false);
    for (final actor in [
      shop.sari,
      rina,
      // Data sesi palsu tidak dipercaya.
      shop.sari.copyWith(role: 'owner'),
    ]) {
      await expectLater(
          shop.reports.daily(actor: actor, businessDate: '2026-12-19'),
          throwsApp('Hanya owner'));
    }
  });

  test('provider: kasir ditolak, owner mendapat pembaruan', () async {
    final shift = await shop.shifts.openShift(user: shop.sari, openingCash: 0);
    await shop.produce({'Topping Oreo': 5});
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(db),
      clockProvider.overrideWithValue(() => shop.now),
    ]);
    addTearDown(container.dispose);
    final provider = dailyReportProvider('2026-12-19');
    final session = container.read(sessionProvider.notifier);
    session.start(shop.sari);
    container.listen(provider, (_, __) {});
    await expectLater(
        container.read(provider.future), throwsApp('Hanya owner'));

    session.start(shop.owner);
    expect((await container.read(provider.future)).total, 0);
    final id = await shop.sell([shop.single('Topping Oreo', 1)]);
    await pumpEventQueue(times: 100);
    expect(container.read(provider).value!.total, 9000);
    await shop.voidSale(id);
    await pumpEventQueue(times: 100);
    expect(container.read(provider).value!.total, 0);
    expect(container.read(provider).value!.voidedTotal, 9000);
    await shop.shifts.closeShift(
        actor: shop.sari,
        shiftId: shift.id,
        countedCash: 0,
        leftovers: shop.counts({'Topping Oreo': 4}));
    await pumpEventQueue(times: 100);
    final last = container.read(provider).value!;
    expect(last.hasOpenShift, isFalse);
    expect(last.stock.single.difference, -1);
  });
}
