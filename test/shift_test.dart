import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/app_exception.dart';
import 'package:kasir_donat/core/ids.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/repositories/auth_repository.dart';
import 'package:kasir_donat/data/repositories/settings_repository.dart';
import 'package:kasir_donat/data/repositories/shift_repository.dart';
import 'package:kasir_donat/domain/cart.dart';

void main() {
  late AppDatabase db;
  late ShiftRepository shifts;
  late User owner, sari, budi;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    shifts = ShiftRepository(db);
    final auth = AuthRepository(db);
    owner = await auth.createFirstOwner(name: 'Katon', pin: '1234');
    sari = await auth.addUser(
        actor: owner, name: 'Sari', role: roleCashier, pin: '1111');
    budi = await auth.addUser(
        actor: owner, name: 'Budi', role: roleCashier, pin: '2222');
  });
  tearDown(() => db.close());

  Future<void> sell(Shift shift, int total, String method,
      {String status = 'completed'}) async {
    final id = newId();
    await db.into(db.sales).insert(SalesCompanion.insert(
          id: id,
          receiptNo: id,
          shiftId: shift.id,
          cashierId: shift.userId,
          deviceId: 'tes',
          businessDate: '2026-12-19',
          createdAt: 0,
          subtotal: total,
          total: total,
          status: status,
        ));
    await db.into(db.payments).insert(PaymentsCompanion.insert(
          id: newId(),
          saleId: id,
          method: method,
          amount: total,
          // Uang diterima lebih besar; yang dihitung tetap nilai transaksinya.
          cashReceived: Value(method == 'cash' ? 100000 : null),
        ));
  }

  test('kas seharusnya = modal + tunai; QRIS dan void tidak ikut', () async {
    final shift = await shifts.openShift(user: sari, openingCash: 200000);
    await sell(shift, 16000, 'cash');
    await sell(shift, 25000, 'cash');
    await sell(shift, 62000, 'qris');
    await sell(shift, 50000, 'cash', status: 'voided');

    final summary = await shifts.summaryOf(shift.id);
    expect(summary.saleCount, 3);
    expect(summary.cashSales, 41000);
    expect(summary.qrisSales, 62000);
    expect(summary.expectedCash, 241000);

    final closed = (await shifts.closeShift(
            actor: sari, shiftId: shift.id, countedCash: 236000))
        .shift;
    expect(closed.status, 'closed');
    expect(closed.expectedCash, 241000);
    expect(closed.cashDifference, -5000);
    expect(closed.closedAt, isNotNull);
  });

  test('hanya satu shift terbuka; setelah ditutup kasir lain bisa buka', () async {
    final shift = await shifts.openShift(user: sari, openingCash: 0);
    await expectLater(shifts.openShift(user: budi, openingCash: 0),
        throwsA(isA<AppException>()));
    await shifts.closeShift(actor: sari, shiftId: shift.id, countedCash: 0);
    await shifts.openShift(user: budi, openingCash: 0);
    expect((await shifts.watchOpenShift().first)!.user.name, 'Budi');
  });

  test('kasir lain tidak bisa menutup, owner bisa, dan hanya sekali', () async {
    final shift = await shifts.openShift(user: sari, openingCash: 1000);
    await expectLater(
        shifts.closeShift(actor: budi, shiftId: shift.id, countedCash: 1000),
        throwsA(isA<AppException>()));
    await shifts.closeShift(actor: owner, shiftId: shift.id, countedCash: 1000);
    await expectLater(
        shifts.closeShift(actor: owner, shiftId: shift.id, countedCash: 0),
        throwsA(isA<AppException>()));
  });

  test('modal dan hitungan kas tidak boleh minus', () async {
    await expectLater(shifts.openShift(user: sari, openingCash: -1),
        throwsA(isA<AppException>()));
    final shift = await shifts.openShift(user: sari, openingCash: 0);
    await expectLater(
        shifts.closeShift(actor: sari, shiftId: shift.id, countedCash: -1),
        throwsA(isA<AppException>()));
  });

  test('perangkat stok tidak bisa membuka shift', () async {
    await (db.update(db.appSettings)..where((t) => t.key.equals('device_role')))
        .write(const AppSettingsCompanion(value: Value('stock')));
    await expectLater(shifts.openShift(user: sari, openingCash: 0),
        throwsA(isA<AppException>()));
  });

  test('riwayat: kasir melihat miliknya, owner melihat semua', () async {
    final shift = await shifts.openShift(user: sari, openingCash: 0);
    await shifts.closeShift(actor: sari, shiftId: shift.id, countedCash: 0);
    await shifts.openShift(user: budi, openingCash: 0);
    expect(await shifts.watchHistory(budi).first, hasLength(1));
    expect(await shifts.watchHistory(owner).first, hasLength(2));
  });

  test('tidak bisa ditutup selama keranjang berisi, juga oleh owner', () async {
    final shift = await shifts.openShift(user: sari, openingCash: 1000);
    final settings = SettingsRepository(db);
    const cart = Cart(id: 'pesanan', lines: [
      CartLine(
        id: 'baris',
        productId: 'p',
        productName: 'Donat Topping',
        unitPrice: 9000,
        isBundle: false,
        flavors: [
          CartFlavor(flavorId: 'f', productId: 'p', name: 'Topping Oreo', qty: 1),
        ],
      ),
    ]);
    await settings.saveCartDraft(cart);
    for (final actor in [sari, owner]) {
      await expectLater(
          shifts.closeShift(actor: actor, shiftId: shift.id, countedCash: 1000),
          throwsA(isA<AppException>().having(
              (e) => e.message, 'message', contains('belum dibayar'))));
    }
    expect((await shifts.watchOpenShift().first)!.shift.closedAt, isNull);

    await settings.saveCartDraft(const Cart(id: 'pesanan'));
    await shifts.closeShift(actor: sari, shiftId: shift.id, countedCash: 1000);
    expect(await shifts.watchOpenShift().first, isNull);
  });
}
