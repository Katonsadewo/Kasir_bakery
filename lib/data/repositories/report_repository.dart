import 'package:drift/drift.dart';

import '../../core/time.dart';
import '../app_database.dart';
import 'auth_repository.dart';
import 'sales_repository.dart';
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

class StockReport {
  const StockReport({
    required this.flavorId,
    required this.name,
    required this.level,
    required this.counted,
  });

  final String flavorId;
  final String name;

  /// Produksi, terjual, dan sisa menurut aplikasi.
  final StockLevel level;

  /// Sisa yang dihitung kasir (entri terbaru); null bila belum dihitung.
  final int? counted;

  /// Sisa dihitung - sisa menurut aplikasi.
  int? get difference =>
      counted == null ? null : counted! - level.available;
}

/// Laporan satu tanggal bisnis. Semua angka penjualan hanya dari transaksi
/// completed; yang divoid ada di [voided].
class DailyReport {
  const DailyReport({
    required this.businessDate,
    required this.total,
    required this.saleCount,
    required this.products,
    required this.flavors,
    required this.methods,
    required this.cashiers,
    required this.voided,
    required this.stock,
    required this.hasOpenShift,
  });

  final String businessDate;
  final int total;
  final int saleCount;

  /// Urutan menu.
  final List<ProductReport> products;

  /// Urutan menu.
  final List<FlavorReport> flavors;
  final List<MethodReport> methods;
  final List<CashierReport> cashiers;

  /// Terbaru lebih dulu.
  final List<SaleSummary> voided;

  /// Rasa yang diproduksi, terjual, atau dihitung hari itu, urutan menu.
  final List<StockReport> stock;

  /// Masih ada shift terbuka untuk tanggal ini, jadi sisa belum final.
  final bool hasOpenShift;

  int get voidedCount => voided.length;
  int get voidedTotal => voided.fold(0, (sum, s) => sum + s.sale.total);
}

/// Laporan khusus owner. Dikelompokkan menurut business_date transaksi,
/// bukan waktu shift.
class ReportRepository {
  ReportRepository(this._db)
      : _auth = AuthRepository(_db),
        _stock = StockRepository(_db);

  final AppDatabase _db;
  final AuthRepository _auth;
  final StockRepository _stock;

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
            _db.stockDays,
            _db.shifts,
            _db.users,
            _db.products,
            _db.flavors,
          })
          .watch()
          .asyncMap((_) => daily(actor: actor, businessDate: businessDate));

  Future<DailyReport> daily({
    required User actor,
    required String businessDate,
  }) {
    // Satu transaksi supaya semua angka berasal dari saat yang sama.
    return _db.transaction(() async {
      await _auth.requireOwner(actor.id);
      final all = await saleSummaries(
              _db, _db.sales.businessDate.equals(businessDate))
          .get();
      final completed = [
        for (final s in all)
          if (!s.isVoided) s,
      ];

      return DailyReport(
        businessDate: businessDate,
        total: completed.fold(0, (sum, s) => sum + s.sale.total),
        saleCount: completed.length,
        products: await _products(businessDate),
        flavors: await _flavors(businessDate),
        methods: _methods(completed),
        cashiers: _cashiers(completed),
        voided: [
          for (final s in all)
            if (s.isVoided) s,
        ],
        stock: await _stockOf(businessDate),
        hasOpenShift: all.any((s) => s.isShiftOpen) ||
            await _hasShiftOpenedOn(businessDate),
      );
    });
  }

  Expression<bool> _completedOn(String businessDate) =>
      _db.sales.businessDate.equals(businessDate) &
      _db.sales.status.equals('completed');

  /// Dikelompokkan per id; namanya diambil dari salinan transaksi terakhir,
  /// jadi ganti nama di tengah hari tidak memecah baris.
  Future<List<ProductReport>> _products(String businessDate) async {
    final rows = await (_db.select(_db.saleItems).join([
      innerJoin(_db.sales, _db.sales.id.equalsExp(_db.saleItems.saleId)),
      innerJoin(
          _db.products, _db.products.id.equalsExp(_db.saleItems.productId)),
    ])
          ..where(_completedOn(businessDate))
          ..orderBy([
            OrderingTerm.asc(_db.products.sortOrder),
            OrderingTerm.asc(_db.sales.createdAt),
            OrderingTerm.asc(_db.saleItems.rowId),
          ]))
        .get();
    final result = <String, ProductReport>{};
    for (final row in rows) {
      final item = row.readTable(_db.saleItems);
      final previous = result[item.productId];
      result[item.productId] = ProductReport(
        productId: item.productId,
        name: item.productName,
        isBundle: row.readTable(_db.products).kind == 'bundle',
        qty: (previous?.qty ?? 0) + item.qty,
        total: (previous?.total ?? 0) + item.lineTotal,
      );
    }
    return result.values.toList();
  }

  Future<List<FlavorReport>> _flavors(String businessDate) async {
    final rows = await (_db.select(_db.saleItemFlavors).join([
      innerJoin(_db.saleItems,
          _db.saleItems.id.equalsExp(_db.saleItemFlavors.saleItemId)),
      innerJoin(_db.sales, _db.sales.id.equalsExp(_db.saleItems.saleId)),
    ])
          ..where(_completedOn(businessDate))
          ..orderBy([
            OrderingTerm.asc(_db.sales.createdAt),
            OrderingTerm.asc(_db.saleItemFlavors.rowId),
          ]))
        .get();
    final names = <String, String>{};
    final counts = <String, int>{};
    for (final row in rows) {
      final flavor = row.readTable(_db.saleItemFlavors);
      names[flavor.flavorId] = flavor.flavorName;
      counts[flavor.flavorId] = (counts[flavor.flavorId] ?? 0) + flavor.qty;
    }
    return [
      for (final (:flavorId, name: _) in await _stock.flavorNames())
        if (counts[flavorId] case final qty?)
          FlavorReport(flavorId: flavorId, name: names[flavorId]!, qty: qty),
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

  Future<List<StockReport>> _stockOf(String businessDate) async {
    final levels = await _stock.levels(businessDate);
    final counts = await (_db.select(_db.stockDays)
          ..where((t) =>
              t.businessDate.equals(businessDate) & t.leftoverQty.isNotNull())
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.rowId),
          ]))
        .get();
    // Entri yang lebih baru menimpa yang lama.
    final counted = {for (final c in counts) c.flavorId: c.leftoverQty!};
    return [
      for (final (:flavorId, :name) in await _stock.flavorNames())
        if (levels[flavorId]!.produced != 0 ||
            levels[flavorId]!.sold != 0 ||
            counted.containsKey(flavorId))
          StockReport(
            flavorId: flavorId,
            name: name,
            level: levels[flavorId]!,
            counted: counted[flavorId],
          ),
    ];
  }

  Future<bool> _hasShiftOpenedOn(String businessDate) async {
    final open = await (_db.select(_db.shifts)
          ..where((t) => t.status.equals('open')))
        .get();
    return open.any((s) => businessDateOf(s.openedAt) == businessDate);
  }
}
