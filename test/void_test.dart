import 'dart:convert';

import 'package:drift/drift.dart' show TableInfo, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/repositories/auth_repository.dart';
import 'package:kasir_donat/data/repositories/device_repository.dart';
import 'package:kasir_donat/domain/cart.dart';

import 'helpers.dart';

void main() {
  late TestShop shop;
  late AppDatabase db;
  late Shift shift;
  late String saleId;

  setUp(() async {
    shop = await TestShop.open();
    db = shop.db;
    shift = await shop.shifts.openShift(user: shop.sari, openingCash: 100000);
    await shop.produce({'Donat': 20, 'Bomboloni': 10});
    saleId = await shop.sell([
      shop.single('Topping Oreo', 2),
      shop.bundle('Paket 3 Topping', {'Topping Oreo': 1, 'Topping Keju': 2}),
    ], payment: const PaymentInput.cash(50000));
  });
  tearDown(() => db.close());

  Future<Sale> sale() =>
      (db.select(db.sales)..where((t) => t.id.equals(saleId))).getSingle();

  Future<void> expectNotVoided() async {
    expect((await sale()).status, 'completed');
    expect(await shop.audit('void_sale'), isEmpty);
  }

  Future<List<String>> rowsOf(List<TableInfo> tables) async => [
        for (final table in tables)
          for (final row in await db
              .customSelect('SELECT * FROM ${table.actualTableName} ORDER BY id')
              .get())
            '${row.data}',
      ];

  test('mengisi kolom void dan audit, data asli tidak berubah', () async {
    final untouched = <TableInfo>[
      db.saleItems,
      db.saleItemFlavors,
      db.payments,
      db.stockDays,
      db.shifts,
    ];
    final before = await sale();
    final rowsBefore = await rowsOf(untouched);
    shop.now = wib(19, 13);
    await shop.voidSale(saleId, reason: '  Salah input ');

    expect(
      await sale(),
      before.copyWith(
        status: 'voided',
        voidReason: const Value('Salah input'),
        voidedBy: Value(shop.owner.id),
        voidedAt: Value(wib(19, 13)),
      ),
    );
    expect(await rowsOf(untouched), rowsBefore);

    final audit = (await shop.audit('void_sale')).single;
    expect(audit.userId, shop.owner.id);
    expect(audit.entityId, saleId);
    expect(jsonDecode(audit.detail!), {
      'actor_id': shop.sari.id,
      'receipt_no': before.receiptNo,
      'total': 43000,
      'reason': 'Salah input',
    });
  });

  test('stok kembali dan kas yang diharapkan turun', () async {
    await shop.sell([shop.single('Topping Keju', 1)],
        payment: const PaymentInput.cash(9000));
    await shop.sell([
      shop.bundle('Paket 3 Bomboloni Classic', {'Bomboloni Classic Vanila': 3}),
    ]);
    expect((await shop.level('Donat')).available, 14);
    expect((await shop.level('Bomboloni')).available, 7);
    expect((await shop.shifts.summaryOf(shift.id)).expectedCash, 152000);

    await shop.voidSale(saleId);
    expect((await shop.level('Donat')).available, 19);
    expect((await shop.level('Bomboloni')).available, 7);
    final summary = await shop.shifts.summaryOf(shift.id);
    expect(summary.expectedCash, 109000);
    expect(summary.saleCount, 2);
  });

  test('stok kembali di tanggal transaksinya, lalu terbawa', () async {
    shop.now = wib(20, 0, 10);
    expect((await shop.level('Donat')).available, 15);
    await shop.voidSale(saleId);
    final donat = await shop.level('Donat');
    expect((donat.carried, donat.sold, donat.available), (20, 0, 20));
    final yesterday = (await shop.reports
            .daily(actor: shop.owner, businessDate: '2026-12-19'))
        .stock
        .first;
    expect((yesterday.level.sold, yesterday.closing), (0, 20));
  });

  test('alasan kosong ditolak tanpa menghitung PIN', () async {
    for (var i = 0; i < 6; i++) {
      await expectLater(shop.voidSale(saleId, pin: '9999', reason: '  '),
          throwsApp('Alasan'));
    }
    await expectNotVoided();
    await shop.voidSale(saleId);
  });

  test('PIN salah ditolak; PIN kasir bukan persetujuan', () async {
    await expectLater(
        shop.voidSale(saleId, pin: '1111'), throwsApp('PIN salah.'));
    await expectLater(
        shop.voidSale(saleId, approver: shop.sari, pin: '1111'),
        throwsApp('Hanya owner'));
    await expectNotVoided();
  });

  test('5x PIN salah mengunci void dan login owner itu, dan bertahan',
      () async {
    for (var i = 0; i < 4; i++) {
      await expectLater(
          shop.voidSale(saleId, pin: '9999'), throwsApp('PIN salah.'));
    }
    await expectLater(
        shop.voidSale(saleId, pin: '9999'), throwsApp('PIN salah 5 kali'));

    // Repository baru = aplikasi dibuka ulang.
    final auth = AuthRepository(db, clock: () => shop.now);
    await expectLater(
        shop.voidSale(saleId), throwsApp('Terlalu banyak PIN salah'));
    await expectLater(auth.login(userId: shop.owner.id, pin: '1234'),
        throwsApp('Terlalu banyak PIN salah'));
    expect(await shop.audit('login_locked'), hasLength(1));
    await expectNotVoided();
    // Pengguna lain tidak ikut terkunci.
    await auth.login(userId: shop.sari.id, pin: '1111');

    shop.now += AuthRepository.lockDuration.inMilliseconds;
    await shop.voidSale(saleId);
    expect((await sale()).status, 'voided');
  });

  test('salah lewat login dan void memakai hitungan yang sama', () async {
    for (var i = 0; i < 3; i++) {
      await expectLater(shop.auth.login(userId: shop.owner.id, pin: '9999'),
          throwsApp('PIN salah.'));
    }
    await expectLater(
        shop.voidSale(saleId, pin: '9999'), throwsApp('PIN salah.'));
    await expectLater(
        shop.voidSale(saleId, pin: '9999'), throwsApp('PIN salah 5 kali'));
  });

  test('percobaan PIN bersamaan tetap terhitung satu per satu', () async {
    final results = await Future.wait([
      for (var i = 0; i < 12; i++)
        shop
            .voidSale(saleId, pin: '9999')
            .then((_) => 'berhasil', onError: (Object e) => '$e'),
    ]);
    expect(results.where((r) => r == 'PIN salah.'), hasLength(4));
    expect(results.where((r) => r.startsWith('PIN salah 5 kali')), hasLength(1));
    expect(results.where((r) => r.startsWith('Terlalu banyak')), hasLength(7));
    await expectLater(shop.voidSale(saleId), throwsApp('Terlalu banyak'));
  });

  test('hanya sekali: kedua kalinya ditolak dan data pertama tetap', () async {
    await shop.voidSale(saleId);
    final first = await sale();
    await expectLater(shop.voidSale(saleId, reason: 'Lain'),
        throwsApp('sudah dibatalkan'));
    expect(await sale(), first);
    expect(await shop.audit('void_sale'), hasLength(1));
  });

  test('dua void bersamaan: hanya satu yang berhasil', () async {
    final results = await Future.wait([
      for (final reason in ['A', 'B'])
        shop
            .voidSale(saleId, reason: reason)
            .then((_) => 'berhasil', onError: (Object e) => '$e'),
    ]);
    expect(results, ['berhasil', 'Transaksi ini sudah dibatalkan.']);
    expect((await sale()).voidReason, 'A');
    expect(await shop.audit('void_sale'), hasLength(1));
  });

  test('ditolak setelah shift ditutup, juga untuk owner', () async {
    await shop.shifts.closeShift(
      actor: shop.sari,
      shiftId: shift.id,
      countedCash: 143000,
      leftovers: shop.counts({'Donat': 15, 'Bomboloni': 10}),
    );
    for (final actor in [shop.sari, shop.owner]) {
      await expectLater(shop.voidSale(saleId, actor: actor),
          throwsApp('sudah ditutup'));
    }
    await expectNotVoided();
  });

  test('kasir lain ditolak, owner boleh', () async {
    final budi = await shop.addCashier('Budi', '2222');
    await expectLater(
        shop.voidSale(saleId, actor: budi), throwsApp('kasir lain'));
    await expectNotVoided();
    await shop.voidSale(saleId, actor: shop.owner);
  });

  test('owner kedua bisa menyetujui; owner nonaktif tidak', () async {
    final rina = await shop.auth.addUser(
        actor: shop.owner, name: 'Rina', role: roleOwner, pin: '5678');
    final other = await shop.sell([shop.single('Topping Oreo', 1)]);
    await shop.voidSale(other, approver: rina, pin: '5678');
    await shop.auth
        .setActive(actor: shop.owner, userId: rina.id, active: false);
    await expectLater(shop.voidSale(saleId, approver: rina, pin: '5678'),
        throwsApp('Hanya owner'));
    expect((await sale()).status, 'completed');
  });

  test('perangkat stok dan transaksi tak dikenal ditolak', () async {
    await expectLater(shop.voidSale('x'), throwsApp('tidak ditemukan'));
    await shop.forceRole(DeviceRole.stock);
    await expectLater(shop.voidSale(saleId), throwsApp('perangkat stok'));
    await expectNotVoided();
  });

  test('gagal mencatat audit membatalkan void', () async {
    await db.customStatement("CREATE TRIGGER gagal BEFORE INSERT ON audit_log "
        "BEGIN SELECT RAISE(ABORT, 'gagal'); END");
    await expectLater(shop.voidSale(saleId), throwsA(anything));
    expect((await sale()).voidedBy, isNull);
    expect((await sale()).status, 'completed');
  });

  test('struk memuat void dan ikut berubah', () async {
    final receipts =
        shop.sales.watchReceipt(saleId, viewer: shop.sari).asBroadcastStream();
    final first = await receipts.first;
    expect(first.voided, isNull);
    expect(first.summary.canVoid, isTrue);

    final next = receipts.firstWhere((r) => r.voided != null);
    await pumpEventQueue();
    await shop.voidSale(saleId);
    final voided = await next;
    expect(voided.voided!.reason, 'Salah input');
    expect(voided.voided!.approvedBy, 'Katon');
    expect(voided.voided!.at, shop.now);
    expect(voided.summary.canVoid, isFalse);
    expect(voided.sale.total, 43000);
    expect(voided.items, hasLength(2));
  });
}
