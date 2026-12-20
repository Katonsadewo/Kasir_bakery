import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/repositories/shift_repository.dart';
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
  Future<ClosedShift> close(Shift shift, Map<String, int> leftovers,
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
      [for (final f in await shop.shifts.stockItemsToCount(shift.id)) f.name];

  test('disimpan sebagai entri baru, termasuk 0, dan menyesuaikan stok',
      () async {
    final shift = await open();
    await shop.produce({'Donat': 10, 'Bomboloni': 3});
    await shop.sell([shop.single('Bomboloni Classic Vanila', 3)]);
    final closed = await close(shift, {'Donat': 8, 'Bomboloni': 0});
    expect(closed.stock.map((c) => (c.name, c.expected, c.counted, c.difference)),
        [('Donat', 10, 8, -2), ('Bomboloni', 0, 0, 0)]);

    final saved = await entries();
    expect({for (final e in saved) e.stockItemId: e.leftoverQty},
        shop.counts({'Donat': 8, 'Bomboloni': 0}));
    expect(saved.map((e) => (e.producedQty, e.businessDate)).toSet(),
        {(0, '2026-12-19')});
    expect(saved.map((e) => e.adjustmentQty), [-2, 0]);
    final donat = await shop.level('Donat');
    expect((donat.expected, donat.adjusted, donat.available), (10, -2, 8));
    expect((await shop.level('Bomboloni')).available, 0);
    expect(await shop.stock.hasProductionToday(), isTrue);
  });

  test('daftar hitungan: yang masih ada atau bergerak selama shift ini',
      () async {
    await shop.addSaltbread();
    final first = await open();
    expect(await toCount(first), isEmpty);
    await shop.produce({'Saltbread Original': 2, 'Donat': 4});
    expect(await toCount(first), ['Donat', 'Saltbread Original']);
    // Sudah 0, tapi bergerak selama shift ini.
    await shop.produce({'Donat': -4});
    expect(await toCount(first), ['Donat', 'Saltbread Original']);
    final id = await shop.sell([shop.single('Saltbread Original', 2)]);
    shop.now += 1000;
    await close(first, {'Donat': 0, 'Saltbread Original': 0});

    shop.now += 1000;
    final second = await open();
    expect(await toCount(second), isEmpty);
    await shop.produce({'Bomboloni': 3});
    final voided =
        await shop.sell([shop.single('Bomboloni Classic Vanila', 3)]);
    await shop.voidSale(voided);
    await shop.discard({'Bomboloni': 3});
    expect(await toCount(second), ['Bomboloni']);
    expect(id, isNotEmpty);
    shop.now += 1000;
    await close(second, {'Bomboloni': 1});

    // Tanpa pergerakan, tapi masih ada.
    shop.now += 1000;
    final third = await open();
    expect(await toCount(third), ['Bomboloni']);
  });

  test('kurang, lebih, atau minus ditolak dan tidak ada yang tersimpan',
      () async {
    final shift = await open();
    await shop.produce({'Donat': 10, 'Bomboloni': 3});
    for (final (leftovers, message) in [
      (<String, int>{}, 'Sisa Donat, Bomboloni belum diisi'),
      ({'Donat': 1}, 'Sisa Bomboloni belum diisi'),
      ({'Donat': 1, 'Bomboloni': -1}, 'Bomboloni tidak boleh minus'),
      ({'Donat': 1, 'Bomboloni': 1, 'Lain': 0}, 'Stok tidak ditemukan'),
    ]) {
      await expectLater(close(shift, leftovers), throwsApp(message));
    }
    // Bergerak setelah layar hitung dibuka.
    await shop.addSaltbread(stock: 2);
    await expectLater(close(shift, {'Donat': 1, 'Bomboloni': 1}),
        throwsApp('Sisa Saltbread Original belum diisi'));
    await shop.menu.addFlavor(
        actor: shop.owner,
        subcategoryId: shop.products['Saltbread']!.id,
        name: 'Keju',
        price: 1000,
        color: shop.flavors['Saltbread Original']!.color);
    await shop.readMenu();
    await expectLater(
        close(shift, {
          'Donat': 1,
          'Bomboloni': 1,
          'Saltbread Original': 1,
          'Saltbread Keju': 0,
        }),
        throwsApp('Saltbread Keju sudah habis sebelum shift ini'));
    expect(await entries(), isEmpty);
    expect((await shop.shifts.watchOpenShift().first)!.shift, shift);
  });

  test('gagal di langkah terakhir membatalkan sisa dan tutup shift', () async {
    final shift = await open();
    await shop.produce({'Donat': 10});
    await db.customStatement("CREATE TRIGGER gagal BEFORE INSERT ON audit_log "
        "WHEN NEW.action = 'close_shift' "
        "BEGIN SELECT RAISE(ABORT, 'gagal'); END");
    await expectLater(close(shift, {'Donat': 10}), throwsA(anything));
    expect(await entries(), isEmpty);
    expect((await shop.shifts.watchOpenShift().first)!.shift, shift);
  });

  test('buka 20.00, tutup 00.30: sisa masuk tanggal tutup shift', () async {
    shop.now = wib(19, 20);
    final shift = await open(cash: 50000);
    await shop.produce({'Donat': 10});
    await shop.sell([shop.single('Topping Oreo', 4)],
        payment: const PaymentInput.cash(36000));

    shop.now = wib(20, 0, 10);
    await shop.produce({'Bomboloni': 5});
    await shop.sell([shop.single('Bomboloni Classic Vanila', 2)],
        payment: const PaymentInput.cash(20000));
    expect(await toCount(shift), ['Donat', 'Bomboloni']);

    shop.now = wib(20, 0, 30);
    final closed =
        await close(shift, {'Donat': 5, 'Bomboloni': 3}, cash: 106000);
    // Kas laci mencakup kedua tanggal.
    expect(closed.shift.expectedCash, 106000);
    expect(closed.shift.cashDifference, 0);
    expect((await entries()).map((e) => e.businessDate).toSet(),
        {'2026-12-20'});

    final before =
        await shop.reports.daily(actor: shop.owner, businessDate: '2026-12-19');
    final after =
        await shop.reports.daily(actor: shop.owner, businessDate: '2026-12-20');
    expect((before.total, after.total), (36000, 20000));
    final donat = before.stock.single;
    expect((donat.counted, donat.difference, donat.closing), (null, null, 6));
    expect(after.stock.map((s) => (s.opening, s.counted, s.difference, s.closing)),
        [(6, 5, -1, 5), (0, 3, 0, 3)]);
  });

  test('dua shift sehari: hitungan terakhir, selisih dijumlahkan', () async {
    final first = await open();
    await shop.produce({'Donat': 10});
    await close(first, {'Donat': 9});
    final second = await open();
    await shop.sell([shop.single('Topping Oreo', 4)]);
    // Jam yang sama: entri yang disisipkan terakhir yang dipakai.
    await close(second, {'Donat': 3});
    expect(await entries(), hasLength(2));
    Future<(int?, int, int?, int?, int?)> row() async {
      final s = (await shop.reports
              .daily(actor: shop.owner, businessDate: '2026-12-19'))
          .stock
          .single;
      return (s.opening, s.expected, s.counted, s.difference, s.closing);
    }

    expect(await row(), (0, 6, 3, -3, 3));
    // Bergerak setelah hitungan terakhir: sisa akhir beda dengan hitungan.
    await shop.produce({'Donat': 5});
    expect(await row(), (0, 11, 3, -3, 8));
  });
}
