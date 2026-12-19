import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/data/app_database.dart';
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

  Future<Shift> open({User? user, int cash = 0}) =>
      shop.shifts.openShift(user: user ?? shop.sari, openingCash: cash);
  Future<Shift> close(Shift shift, Map<String, int> leftovers,
          {int cash = 0}) =>
      shop.shifts.closeShift(
          actor: shop.owner,
          shiftId: shift.id,
          countedCash: cash,
          leftovers: shop.counts(leftovers));
  Future<List<StockDay>> entries() => (db.select(db.stockDays)
        ..where((t) => t.leftoverQty.isNotNull()))
      .get();
  Future<List<String>> toCount(Shift shift) async =>
      [for (final f in await shop.shifts.flavorsToCount(shift.id)) f.name];

  test('disimpan sebagai entri baru, termasuk 0, tanpa mengubah stok',
      () async {
    final shift = await open();
    await shop.produce({'Topping Oreo': 10, 'Topping Keju': 3});
    await shop.sell([shop.single('Topping Keju', 3)]);
    await close(shift, {'Topping Oreo': 8, 'Topping Keju': 0});

    final saved = await entries();
    expect({for (final e in saved) e.flavorId: e.leftoverQty},
        shop.counts({'Topping Oreo': 8, 'Topping Keju': 0}));
    expect(saved.map((e) => (e.producedQty, e.businessDate)).toSet(),
        {(0, '2026-12-19')});
    expect((await shop.level('Topping Oreo')).available, 10);
    expect((await shop.level('Topping Keju')).available, 0);
    expect(await shop.stock.hasProductionToday(), isTrue);
  });

  test('daftar rasa: hanya yang diproduksi, urutan menu, termasuk nonaktif',
      () async {
    final shift = await open();
    expect(await toCount(shift), isEmpty);
    await shop.produce({
      'Bomboloni Premium Lotus': 2,
      'Topping Oreo': 5,
      'Topping Lotus': 2,
      'Klasik Original': 4,
    });
    // Salah ketik yang sudah dikoreksi habis tidak perlu dihitung.
    await shop.produce({'Klasik Original': -4});
    await (db.update(db.flavors)
          ..where((t) => t.id.equals(shop.flavors['Topping Oreo']!.id)))
        .write(const FlavorsCompanion(isActive: Value(false)));
    expect(await toCount(shift),
        ['Topping Lotus', 'Topping Oreo', 'Bomboloni Premium Lotus']);
  });

  test('kurang, lebih, atau minus ditolak dan tidak ada yang tersimpan',
      () async {
    final shift = await open();
    await shop.produce({'Topping Oreo': 10, 'Topping Keju': 3});
    for (final (leftovers, message) in [
      (<String, int>{}, 'Sisa Topping Oreo belum diisi'),
      ({'Topping Oreo': 1}, 'Sisa Topping Keju belum diisi'),
      ({'Topping Oreo': 1, 'Topping Keju': -1}, 'Topping Keju tidak boleh minus'),
      (
        {'Topping Oreo': 1, 'Topping Keju': 1, 'Klasik Original': 0},
        'Klasik Original tidak diproduksi'
      ),
    ]) {
      await expectLater(close(shift, leftovers), throwsApp(message));
    }
    expect(await entries(), isEmpty);
    expect((await shop.shifts.watchOpenShift().first)!.shift, shift);
  });

  test('gagal di langkah terakhir membatalkan sisa dan tutup shift', () async {
    final shift = await open();
    await shop.produce({'Topping Oreo': 10});
    await db.customStatement("CREATE TRIGGER gagal BEFORE INSERT ON audit_log "
        "WHEN NEW.action = 'close_shift' "
        "BEGIN SELECT RAISE(ABORT, 'gagal'); END");
    await expectLater(close(shift, {'Topping Oreo': 10}), throwsA(anything));
    expect(await entries(), isEmpty);
    expect((await shop.shifts.watchOpenShift().first)!.shift, shift);
  });

  test('buka 20.00, tutup 00.30: sisa masuk tanggal buka shift', () async {
    shop.now = wib(19, 20);
    final shift = await open(cash: 50000);
    await shop.produce({'Topping Oreo': 10});
    await shop.sell([shop.single('Topping Oreo', 4)],
        payment: const PaymentInput.cash(36000));

    shop.now = wib(20, 0, 10);
    // Produksi tanggal baru tidak ikut dihitung di shift ini.
    await shop.produce({'Topping Keju': 5});
    await shop.sell([shop.single('Topping Keju', 2)],
        payment: const PaymentInput.cash(18000));
    expect(await toCount(shift), ['Topping Oreo']);

    shop.now = wib(20, 0, 30);
    final closed = await close(shift, {'Topping Oreo': 5}, cash: 104000);
    // Kas laci mencakup kedua tanggal.
    expect(closed.expectedCash, 104000);
    expect(closed.cashDifference, 0);
    expect((await entries()).single.businessDate, '2026-12-19');

    final before =
        await shop.reports.daily(actor: shop.owner, businessDate: '2026-12-19');
    final after =
        await shop.reports.daily(actor: shop.owner, businessDate: '2026-12-20');
    expect((before.total, after.total), (36000, 18000));
    expect(before.stock.single.difference, -1);
    expect(after.stock.single.name, 'Topping Keju');
    expect(after.stock.single.counted, isNull);
  });

  test('beberapa shift sehari memakai sisa terbaru', () async {
    final first = await open();
    await shop.produce({'Topping Oreo': 10});
    await close(first, {'Topping Oreo': 10});
    final second = await open();
    await shop.sell([shop.single('Topping Oreo', 4)]);
    // Jam yang sama: entri yang disisipkan terakhir yang dipakai.
    await close(second, {'Topping Oreo': 5});

    expect(await entries(), hasLength(2));
    final report =
        await shop.reports.daily(actor: shop.owner, businessDate: '2026-12-19');
    expect(report.stock.single.counted, 5);
    expect(report.stock.single.difference, -1);
  });
}
