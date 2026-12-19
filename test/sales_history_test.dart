import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/data/repositories/sales_repository.dart';

import 'helpers.dart';

void main() {
  late TestShop shop;
  late User budi;

  setUp(() async {
    shop = await TestShop.open();
    budi = await shop.addCashier('Budi', '2222');
  });
  tearDown(() => shop.db.close());

  Future<List<SaleSummary>> history(User viewer) => shop.sales
      .watchSales(viewer: viewer, businessDate: '2026-12-19')
      .first;
  Future<List<String>> ids(User viewer) async =>
      [for (final s in await history(viewer)) s.sale.id];

  Future<void> close(Shift shift, Map<String, int> leftovers) =>
      shop.shifts.closeShift(
          actor: shop.owner,
          shiftId: shift.id,
          countedCash: 0,
          leftovers: shop.counts(leftovers));

  test('terbaru lebih dulu; kasir hanya shift miliknya, owner semua', () async {
    final first = await shop.shifts.openShift(user: shop.sari, openingCash: 0);
    await shop.produce({'Topping Oreo': 10});
    final a = await shop.sell([shop.single('Topping Oreo', 1)]);
    // Jam yang sama: urutan sisip yang menentukan.
    final b = await shop.sell([shop.single('Topping Oreo', 2)]);
    await close(first, {'Topping Oreo': 7});
    await shop.shifts.openShift(user: budi, openingCash: 0);
    final c = await shop.sell([shop.single('Topping Oreo', 3)], cashier: budi);

    expect(await ids(shop.sari), [b, a]);
    expect(await ids(budi), [c]);
    expect(await ids(shop.owner), [c, b, a]);

    final all = await history(shop.owner);
    expect(all.map((s) => s.cashierName), ['Budi', 'Sari', 'Sari']);
    expect(all.map((s) => s.isShiftOpen), [true, false, false]);
    expect(all.map((s) => s.canVoid), [true, false, false]);
    expect(all.first.payment.method, 'qris');

    expect((await shop.sales.receiptOf(a, viewer: shop.owner)).cashierName,
        'Sari');
    await expectLater(
        shop.sales.receiptOf(a, viewer: budi), throwsApp('kasir lain'));
    await expectLater(shop.sales.watchReceipt(c, viewer: shop.sari).first,
        throwsApp('kasir lain'));
  });

  test('shift lewat tengah malam tetap terlihat sampai ditutup', () async {
    final shift = await shop.shifts.openShift(user: shop.sari, openingCash: 0);
    await shop.produce({'Topping Oreo': 10});
    final id = await shop.sell([shop.single('Topping Oreo', 1)]);
    Future<int> countOn(String date) async => (await shop.sales
            .watchSales(viewer: shop.sari, businessDate: date)
            .first)
        .length;
    shop.now = wib(20, 0, 10);
    expect(await countOn('2026-12-20'), 1);
    await shop.voidSale(id);
    expect(await countOn('2026-12-20'), 1);
    await close(shift, {'Topping Oreo': 10});
    expect(await countOn('2026-12-20'), 0);
    expect(await countOn('2026-12-19'), 1);
  });

  test('provider mengikuti pengguna yang masuk dan void', () async {
    await shop.shifts.openShift(user: shop.sari, openingCash: 0);
    await shop.produce({'Topping Oreo': 10});
    final id = await shop.sell([shop.single('Topping Oreo', 1)]);
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(shop.db),
      clockProvider.overrideWithValue(() => shop.now),
    ]);
    addTearDown(container.dispose);
    final session = container.read(sessionProvider.notifier);
    session.start(shop.sari);
    container.listen(todaySalesProvider, (_, __) {});
    container.listen(receiptProvider(id), (_, __) {});
    expect(await container.read(todaySalesProvider.future), hasLength(1));
    expect((await container.read(receiptProvider(id).future)).voided, isNull);

    await shop.voidSale(id);
    await pumpEventQueue();
    expect(container.read(todaySalesProvider).value!.single.isVoided, isTrue);
    expect(container.read(receiptProvider(id)).value!.voided, isNotNull);

    session.start(budi);
    expect(await container.read(todaySalesProvider.future), isEmpty);
    await expectLater(
        container.read(receiptProvider(id).future), throwsApp('kasir lain'));
  });
}
