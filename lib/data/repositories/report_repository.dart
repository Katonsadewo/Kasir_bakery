import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/time.dart';
import '../../domain/availability.dart';
import '../../domain/report_period.dart';
import '../app_database.dart';
import 'auth_repository.dart';
import 'menu_repository.dart';
import 'sales_repository.dart';
import 'settings_repository.dart';
import 'shift_repository.dart';
import 'stock_repository.dart';

/// Penjualan satu jenis satuan atau paket.
class ProductReport {
  const ProductReport({
    required this.productId,
    required this.name,
    required this.isBundle,
    required this.qty,
    required this.total,
  });

  final String productId;
  final String name;
  final bool isBundle;
  final int qty;
  final int total;
}

/// Pcs satu rasa yang terjual, termasuk yang di dalam paket.
class FlavorReport {
  const FlavorReport(
      {required this.flavorId, required this.name, required this.qty});

  final String flavorId;
  final String name;
  final int qty;
}

/// Penjualan satu cara bayar: cash atau qris.
class MethodReport {
  const MethodReport(
      {required this.method, required this.count, required this.total});

  final String method;
  final int count;
  final int total;
}

class CashierReport {
  const CashierReport({
    required this.cashierId,
    required this.name,
    required this.count,
    required this.total,
  });

  final String cashierId;
  final String name;
  final int count;
  final int total;
}

/// Penjualan satu tanggal bisnis.
class DayReport {
  const DayReport(
      {required this.businessDate, required this.count, required this.total});

  final String businessDate;
  final int count;
  final int total;
}

/// Satu stok induk pada satu tanggal bisnis.
class StockReport {
  const StockReport({
    required this.businessDate,
    required this.level,
    required this.counted,
  });

  final String businessDate;

  /// Nama, produksi, terjual, dan sisa menurut aplikasi.
  final StockLevel level;

  /// Sisa yang dihitung kasir (entri terbaru); null bila belum dihitung.
  final int? counted;

  String get stockItemId => level.stockItemId;
  String get name => level.name;

  /// Sisa dihitung - sisa menurut aplikasi; null bila belum dihitung.
  int? get difference =>
      counted == null ? null : counted! - level.available;
}

/// Jumlah satu stok induk dalam satu periode.
class StockTotal {
  const StockTotal({
    required this.level,
    required this.days,
    required this.countedDays,
    required this.counted,
    required this.difference,
  });

  /// Jumlah produksi, terjual, dan sisa semua tanggal.
  final StockLevel level;

  /// Banyaknya tanggal yang ada catatan stoknya, dan yang sisanya dihitung.
  final int days;
  final int countedDays;

  /// Hanya dari tanggal yang sisanya dihitung; null bila tidak ada.
  final int? counted;
  final int? difference;
}

/// Laporan harian adalah laporan periode satu hari.
typedef DailyReport = PeriodReport;

/// Laporan satu periode tanggal bisnis, dipakai layar laporan dan berkas
/// unduhan. Semua angka penjualan hanya dari transaksi completed; yang divoid
/// ada di [voided].
class PeriodReport {
  const PeriodReport({
    required this.period,
    required this.storeName,
    required this.total,
    required this.saleCount,
    required this.days,
    required this.products,
    required this.flavors,
    required this.methods,
    required this.cashiers,
    required this.voided,
    required this.stock,
    required this.stockTotals,
    required this.sales,
    required this.shifts,
  });

  final ReportPeriod period;
  final String storeName;
  final int total;
  final int saleCount;

  /// Setiap tanggal dalam periode, termasuk yang tanpa penjualan.
  final List<DayReport> days;

  /// Urutan menu.
  final List<ProductReport> products;

  /// Urutan menu.
  final List<FlavorReport> flavors;
  final List<MethodReport> methods;
  final List<CashierReport> cashiers;

  /// Terbaru lebih dulu.
  final List<SaleSummary> voided;

  /// Stok induk yang diproduksi, terjual, atau dihitung, per tanggal.
  final List<StockReport> stock;

  /// [stock] dijumlahkan per stok induk untuk seluruh periode.
  final List<StockTotal> stockTotals;

  /// Semua transaksi beserta isinya, termasuk yang divoid; terlama lebih dulu.
  final List<Receipt> sales;

  /// Shift yang dibuka dalam periode atau punya transaksi dalam periode;
  /// terlama lebih dulu.
  final List<ShiftWithUser> shifts;

  /// Tanggal laporan harian.
  String get businessDate => period.from;

  /// Masih ada shift terbuka untuk periode ini, jadi sisa belum final.
  bool get hasOpenShift => shifts.any((s) => s.shift.status == 'open');

  int get voidedCount => voided.length;
  int get voidedTotal => voided.fold(0, (sum, s) => sum + s.sale.total);

  /// Total satu cara bayar: cash atau qris.
  int methodTotal(String method) => methods
      .where((m) => m.method == method)
      .fold(0, (sum, m) => sum + m.total);
}

/// Jenis berkas unduhan. Nama enum = ekstensi berkas.
enum ExportFormat {
  xlsx('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
  pdf('application/pdf');

  const ExportFormat(this.mimeType);
  final String mimeType;
}

/// Cara berkas keluar dari aplikasi. Nama enum = nilai di audit_log.
enum ExportMethod { simpan, bagikan }

/// Laporan khusus owner. Dikelompokkan menurut business_date transaksi,
/// bukan waktu shift.
class ReportRepository {
  ReportRepository(this._db, {int Function() clock = nowMs})
      : _now = clock,
        _auth = AuthRepository(_db, clock: clock),
        _stock = StockRepository(_db, clock: clock),
        _settings = SettingsRepository(_db);

  final AppDatabase _db;
  final int Function() _now;
  final AuthRepository _auth;
  final StockRepository _stock;
  final SettingsRepository _settings;

  Stream<DailyReport> watchDaily({
    required User actor,
    required String businessDate,
  }) =>
      // Hanya pemicu: drift membagi stream untuk SQL yang sama, jadi teks
      // query ini jangan dipakai di tempat lain dengan readsFrom berbeda.
      _db
          .customSelect('SELECT 1 AS laporan_harian', readsFrom: {
            _db.sales,
            _db.saleItems,
            _db.saleItemFlavors,
            _db.payments,
            _db.stockItems,
            _db.stockDays,
            _db.shifts,
            _db.users,
            _db.categories,
            _db.products,
            _db.flavors,
            _db.appSettings,
          })
          .watch()
          .asyncMap((_) => daily(actor: actor, businessDate: businessDate));

  Future<DailyReport> daily({
    required User actor,
    required String businessDate,
  }) =>
      period(actor: actor, period: ReportPeriod.today(businessDate));

  Future<PeriodReport> period({
    required User actor,
    required ReportPeriod period,
  }) {
    // Satu transaksi supaya semua angka berasal dari saat yang sama.
    return _db.transaction(() async {
      await _auth.requireOwner(actor.id);
      final storeName = await _settings.storeName();
      final inPeriod =
          _db.sales.businessDate.isBetweenValues(period.from, period.to);
      final newestFirst = await saleSummaries(_db, inPeriod).get();
      final items = await receiptItems(_db, inPeriod);
      final sales = [
        for (final summary in newestFirst.reversed)
          Receipt(
            storeName: storeName,
            summary: summary,
            items: items[summary.sale.id] ?? const [],
          ),
      ];
      final completed = [
        for (final s in sales)
          if (!s.summary.isVoided) s,
      ];
      final summaries = [for (final s in completed) s.summary];
      final stock = await _stockOf(period);

      return PeriodReport(
        period: period,
        storeName: storeName,
        total: completed.fold(0, (sum, s) => sum + s.sale.total),
        saleCount: completed.length,
        days: _days(period, summaries),
        products: await _products(completed),
        flavors: await _flavors(completed),
        methods: _methods(summaries),
        cashiers: _cashiers(summaries),
        voided: [
          for (final s in newestFirst)
            if (s.isVoided) s,
        ],
        stock: stock,
        stockTotals: await _stockTotals(period, stock),
        sales: sales,
        shifts: await _shifts(period, inPeriod),
      );
    });
  }

  /// Mencatat unduhan laporan. Dipanggil setelah berkas benar-benar disimpan
  /// atau dibagikan.
  Future<void> recordExport({
    required User actor,
    required ReportPeriod period,
    required ExportFormat format,
    required ExportMethod method,
  }) {
    return _db.transaction(() async {
      await _auth.requireOwner(actor.id);
      await _db.into(_db.auditLog).insert(AuditLogCompanion.insert(
            id: newId(),
            userId: Value(actor.id),
            action: 'export_report',
            entity: 'report',
            detail: Value(jsonEncode({
              'format': format.name,
              'from': period.from,
              'to': period.to,
              'cara': method.name,
            })),
            createdAt: _now(),
          ));
    });
  }

  List<DayReport> _days(ReportPeriod period, List<SaleSummary> completed) {
    final result = {
      for (final date in period.dates)
        date: DayReport(businessDate: date, count: 0, total: 0),
    };
    for (final SaleSummary(:sale) in completed) {
      final previous = result[sale.businessDate]!;
      result[sale.businessDate] = DayReport(
        businessDate: sale.businessDate,
        count: previous.count + 1,
        total: previous.total + sale.total,
      );
    }
    return result.values.toList();
  }

  /// Per id dan nama saat dijual: yang berganti nama tetap terpisah, supaya
  /// laporan lama tidak memakai nama baru.
  Future<List<ProductReport>> _products(List<Receipt> completed) async {
    final result = <String, Map<String, ProductReport>>{};
    for (final line in completed.expand((s) => s.items)) {
      final item = line.item;
      final names = result[item.productId] ??= {};
      final previous = names[item.productName];
      names[item.productName] = ProductReport(
        productId: item.productId,
        name: item.productName,
        isBundle: line.isBundle,
        qty: (previous?.qty ?? 0) + item.qty,
        total: (previous?.total ?? 0) + item.lineTotal,
      );
    }
    final menu = (await MenuRepository(_db).load()).catalog;
    return [
      for (final id in menu.products.keys) ...?result[id]?.values,
    ];
  }

  /// Dikelompokkan seperti [_products].
  Future<List<FlavorReport>> _flavors(List<Receipt> completed) async {
    final counts = <String, Map<String, int>>{};
    for (final flavor
        in completed.expand((s) => s.items).expand((i) => i.flavors)) {
      final names = counts[flavor.flavorId] ??= {};
      names[flavor.flavorName] = (names[flavor.flavorName] ?? 0) + flavor.qty;
    }
    return [
      for (final (:flavorId, name: _) in await _stock.flavorNames())
        for (final MapEntry(key: name, value: qty)
            in counts[flavorId]?.entries ?? const <MapEntry<String, int>>[])
          FlavorReport(flavorId: flavorId, name: name, qty: qty),
    ];
  }

  List<MethodReport> _methods(List<SaleSummary> completed) {
    final result = <String, MethodReport>{};
    for (final SaleSummary(:payment) in completed) {
      final previous = result[payment.method];
      result[payment.method] = MethodReport(
        method: payment.method,
        count: (previous?.count ?? 0) + 1,
        total: (previous?.total ?? 0) + payment.amount,
      );
    }
    return result.values.toList()
      ..sort((a, b) => a.method.compareTo(b.method));
  }

  List<CashierReport> _cashiers(List<SaleSummary> completed) {
    final result = <String, CashierReport>{};
    for (final SaleSummary(:sale, :cashierName) in completed) {
      final previous = result[sale.cashierId];
      result[sale.cashierId] = CashierReport(
        cashierId: sale.cashierId,
        name: cashierName,
        count: (previous?.count ?? 0) + 1,
        total: (previous?.total ?? 0) + sale.total,
      );
    }
    return result.values.toList()..sort((a, b) => a.name.compareTo(b.name));
  }

  Future<List<StockReport>> _stockOf(ReportPeriod period) async {
    final levels = await _stock.levelsBetween(period.from, period.to);
    final counts = await (_db.select(_db.stockDays)
          ..where((t) =>
              t.businessDate.isBetweenValues(period.from, period.to) &
              t.leftoverQty.isNotNull())
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.rowId),
          ]))
        .get();
    // Entri yang lebih baru menimpa yang lama.
    final counted = {
      for (final c in counts) (c.businessDate, c.stockItemId): c.leftoverQty!,
    };
    return [
      for (final date in levels.keys)
        for (final level in levels[date]!.values)
          if (level.produced != 0 ||
              level.sold != 0 ||
              counted.containsKey((date, level.stockItemId)))
            StockReport(
              businessDate: date,
              level: level,
              counted: counted[(date, level.stockItemId)],
            ),
    ];
  }

  Future<List<StockTotal>> _stockTotals(
      ReportPeriod period, List<StockReport> stock) async {
    int sum(Iterable<int> values) => values.fold(0, (a, b) => a + b);
    final result = <StockTotal>[];
    // Semua stok induk, dalam urutan tampil.
    for (final item in (await _stock.levels(period.from)).values) {
      final rows = stock.where((r) => r.stockItemId == item.stockItemId);
      if (rows.isEmpty) continue;
      final counted = rows.where((r) => r.counted != null);
      result.add(StockTotal(
        level: StockLevel(
          stockItemId: item.stockItemId,
          name: item.name,
          produced: sum(rows.map((r) => r.level.produced)),
          sold: sum(rows.map((r) => r.level.sold)),
        ),
        days: rows.length,
        countedDays: counted.length,
        counted: counted.isEmpty ? null : sum(counted.map((r) => r.counted!)),
        difference:
            counted.isEmpty ? null : sum(counted.map((r) => r.difference!)),
      ));
    }
    return result;
  }

  Future<List<ShiftWithUser>> _shifts(
      ReportPeriod period, Expression<bool> salesInPeriod) async {
    final withSales = _db.selectOnly(_db.sales)
      ..addColumns([_db.sales.shiftId])
      ..where(salesInPeriod);
    final openedAt = _db.shifts.openedAt;
    final rows = await (_db.select(_db.shifts).join([
      innerJoin(_db.users, _db.users.id.equalsExp(_db.shifts.userId)),
    ])
          ..where((openedAt.isBiggerOrEqualValue(
                      startOfBusinessDate(period.from)) &
                  openedAt.isSmallerThanValue(
                      startOfBusinessDate(addDays(period.to, 1)))) |
              _db.shifts.id.isInQuery(withSales))
          ..orderBy([OrderingTerm.asc(openedAt)]))
        .get();
    return [
      for (final row in rows)
        ShiftWithUser(row.readTable(_db.shifts), row.readTable(_db.users)),
    ];
  }
}
