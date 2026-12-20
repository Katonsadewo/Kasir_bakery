import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/app_exception.dart';
import '../../core/ids.dart';
import '../../core/time.dart';
import '../app_database.dart';
import 'auth_repository.dart';
import 'device_repository.dart';
import 'settings_repository.dart';
import 'stock_repository.dart';

class ShiftWithUser {
  const ShiftWithUser(this.shift, this.user);
  final Shift shift;
  final User user;
}

/// Ringkasan penjualan satu shift. Transaksi void tidak dihitung.
class ShiftSummary {
  const ShiftSummary({
    required this.openingCash,
    required this.saleCount,
    required this.cashSales,
    required this.qrisSales,
  });

  final int openingCash;
  final int saleCount;
  final int cashSales;
  final int qrisSales;

  /// Kas yang seharusnya ada di laci.
  int get expectedCash => openingCash + cashSales;
}

/// Shift yang baru ditutup beserta hasil hitung stoknya, untuk ditampilkan
/// setelah tersimpan.
class ClosedShift {
  const ClosedShift(this.shift, this.stock);

  final Shift shift;

  /// Semua stok yang dihitung, dalam urutan tampil.
  final List<StockCount> stock;
}

class ShiftRepository {
  ShiftRepository(
    this._db, {
    int Function() clock = nowMs,
    Future<void> Function()? waitForCart,
  })  : _now = clock,
        _waitForCart = waitForCart,
        _stock = StockRepository(_db, clock: clock);

  final AppDatabase _db;
  final int Function() _now;
  final StockRepository _stock;

  /// Menunggu perubahan keranjang yang masih disimpan, supaya pemeriksaan
  /// keranjang di [closeShift] memakai isi terakhir.
  final Future<void> Function()? _waitForCart;

  /// Shift yang sedang terbuka di perangkat ini, atau null.
  Stream<ShiftWithUser?> watchOpenShift() {
    final query = _joined()..where(_db.shifts.status.equals('open'));
    return query.watch().map((rows) => rows.isEmpty ? null : _read(rows.first));
  }

  /// Riwayat terbaru lebih dulu. Owner melihat semua, kasir hanya miliknya.
  Stream<List<ShiftWithUser>> watchHistory(User viewer, {int limit = 100}) {
    final query = _joined()
      ..orderBy([OrderingTerm.desc(_db.shifts.openedAt)])
      ..limit(limit);
    if (!viewer.isOwner) query.where(_db.shifts.userId.equals(viewer.id));
    return query.watch().map((rows) => rows.map(_read).toList());
  }

  /// Laci kas hanya satu, jadi hanya boleh ada satu shift terbuka.
  Future<Shift> openShift({required User user, required int openingCash}) {
    return _db.transaction(() async {
      if (openingCash < 0) throw const AppException('Modal kas tidak boleh minus.');

      await DeviceRepository(_db).requireCashier('membuka shift');

      final open = await (_joined()..where(_db.shifts.status.equals('open'))).get();
      if (open.isNotEmpty) {
        throw AppException(
            'Shift ${_read(open.first).user.name} masih terbuka. Tutup dulu.');
      }

      final shift = await _db.into(_db.shifts).insertReturning(
            ShiftsCompanion.insert(
              id: newId(),
              userId: user.id,
              openedAt: _now(),
              openingCash: openingCash,
              status: 'open',
            ),
          );
      await _audit(user.id, 'open_shift', shift.id, {'opening_cash': openingCash});
      return shift;
    });
  }

  Future<ShiftSummary> summaryOf(String shiftId) async {
    final shift = await _shiftById(shiftId);
    final sales = await (_db.select(_db.sales)
          ..where((t) => t.shiftId.equals(shiftId) & t.status.equals('completed')))
        .get();

    final total = _db.payments.amount.sum();
    final query = _db.selectOnly(_db.payments).join([
      innerJoin(_db.sales, _db.sales.id.equalsExp(_db.payments.saleId),
          useColumns: false),
    ])
      ..addColumns([_db.payments.method, total])
      ..where(_db.sales.shiftId.equals(shiftId) &
          _db.sales.status.equals('completed'))
      ..groupBy([_db.payments.method]);
    final byMethod = {
      for (final row in await query.get())
        row.read(_db.payments.method)!: row.read(total) ?? 0,
    };

    return ShiftSummary(
      openingCash: shift.openingCash,
      saleCount: sales.length,
      cashSales: byMethod['cash'] ?? 0,
      qrisSales: byMethod['qris'] ?? 0,
    );
  }

  /// Stok yang sisanya wajib diisi saat menutup shift ini; lihat
  /// [StockRepository.itemsToCount].
  Future<List<StockItemName>> stockItemsToCount(String shiftId) async =>
      _stock.itemsToCount(await _shiftById(shiftId));

  /// Selisih = hitungan kasir - kas yang diharapkan. Kasir hanya bisa menutup
  /// shift miliknya; owner bisa menutup shift siapa saja (misal kasir lupa).
  /// Siapa pun yang menutup, keranjang harus kosong dulu.
  ///
  /// [leftovers] = sisa per id stok, tepat untuk [stockItemsToCount]. Stok
  /// menjadi sama dengan hitungan ini.
  Future<ClosedShift> closeShift({
    required User actor,
    required String shiftId,
    required int countedCash,
    Map<String, int> leftovers = const {},
  }) async {
    await _waitForCart?.call();
    return _db.transaction(() async {
      if (countedCash < 0) throw const AppException('Hitungan kas tidak boleh minus.');
      final shift = await _shiftById(shiftId);
      if (shift.status != 'open') {
        throw const AppException('Shift ini sudah ditutup.');
      }
      if (shift.userId != actor.id && !actor.isOwner) {
        throw const AppException('Hanya pemilik shift atau owner yang bisa menutupnya.');
      }
      if (await SettingsRepository(_db).cartDraft() != null) {
        throw const AppException(
            'Masih ada pesanan yang belum dibayar. Selesaikan atau kosongkan dulu.');
      }

      final counts =
          await _stock.addCounts(shift: shift, leftovers: leftovers);

      final expected = (await summaryOf(shiftId)).expectedCash;
      final difference = countedCash - expected;
      await (_db.update(_db.shifts)..where((t) => t.id.equals(shiftId))).write(
        ShiftsCompanion(
          closedAt: Value(_now()),
          expectedCash: Value(expected),
          countedCash: Value(countedCash),
          cashDifference: Value(difference),
          status: const Value('closed'),
        ),
      );
      await _audit(actor.id, 'close_shift', shiftId, {
        'expected_cash': expected,
        'counted_cash': countedCash,
        'cash_difference': difference,
        'leftovers': leftovers,
        'stock_differences': {
          for (final c in counts) c.stockItemId: c.difference,
        },
      });
      return ClosedShift(await _shiftById(shiftId), counts);
    });
  }

  JoinedSelectStatement<HasResultSet, dynamic> _joined() =>
      _db.select(_db.shifts).join([
        innerJoin(_db.users, _db.users.id.equalsExp(_db.shifts.userId)),
      ]);

  ShiftWithUser _read(TypedResult row) =>
      ShiftWithUser(row.readTable(_db.shifts), row.readTable(_db.users));

  Future<Shift> _shiftById(String id) async {
    final shift = await (_db.select(_db.shifts)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (shift == null) throw const AppException('Shift tidak ditemukan.');
    return shift;
  }

  Future<void> _audit(
          String userId, String action, String shiftId, Map<String, Object?> detail) =>
      _db.into(_db.auditLog).insert(AuditLogCompanion.insert(
            id: newId(),
            userId: Value(userId),
            action: action,
            entity: 'shifts',
            entityId: Value(shiftId),
            detail: Value(jsonEncode(detail)),
            createdAt: _now(),
          ));
}
