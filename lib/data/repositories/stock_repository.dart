import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/app_exception.dart';
import '../../core/ids.dart';
import '../../core/time.dart';
import '../../domain/cart.dart';
import '../app_database.dart';
import 'settings_repository.dart';

class StockLevel {
  const StockLevel({required this.produced, required this.sold});

  final int produced;
  final int sold;

  int get available => produced - sold;
}

/// Rasa beserta nama lengkapnya, misal "Topping Oreo".
typedef FlavorName = ({String flavorId, String name});

/// Stok per rasa untuk satu hari bisnis. Setiap hari mulai dari 0.
class StockRepository {
  StockRepository(this._db, {int Function() clock = nowMs}) : _now = clock;

  final AppDatabase _db;
  final int Function() _now;

  Stream<Map<String, StockLevel>> watchLevels(String businessDate) =>
      _query(businessDate, businessDate).watch().map(_read);

  Future<Map<String, StockLevel>> levels(String businessDate) async =>
      _read(await _query(businessDate, businessDate).get());

  /// Stok per tanggal lalu per id rasa, hanya yang ada catatannya. [from] dan
  /// [to] termasuk.
  Future<Map<String, Map<String, StockLevel>>> levelsBetween(
      String from, String to) async {
    final result = <String, Map<String, StockLevel>>{};
    for (final row in await _query(from, to).get()) {
      final date = row.readNullable<String>('business_date');
      if (date == null) continue;
      (result[date] ??= {})[row.read<String>('flavor_id')] = _level(row);
    }
    return result;
  }

  /// Apakah produksi hari ini sudah pernah dicatat.
  Future<bool> hasProductionToday() async {
    final rows = await (_db.select(_db.stockDays)
          ..where((t) =>
              t.businessDate.equals(businessDateOf(_now())) &
              t.producedQty.equals(0).not())
          ..limit(1))
        .get();
    return rows.isNotEmpty;
  }

  /// Mencatat produksi hari ini sebagai entri baru per rasa. Angka minus
  /// adalah koreksi salah ketik; stok tidak pernah boleh jadi minus.
  Future<void> addProduction({
    required User actor,
    required Map<String, int> changes,
  }) {
    return _db.transaction(() async {
      final entries = changes.entries.where((e) => e.value != 0).toList();
      if (entries.isEmpty) {
        throw const AppException('Belum ada jumlah yang diisi.');
      }

      final now = _now();
      final date = businessDateOf(now);
      final current = await levels(date);
      final deviceId = await SettingsRepository(_db).deviceId();

      for (final entry in entries) {
        final level = current[entry.key];
        if (level == null) throw const AppException('Rasa tidak ditemukan.');
        if (level.available + entry.value < 0) {
          throw AppException('Koreksi ${await _labelOf(entry.key)} terlalu '
              'besar: sisa stok hanya ${level.available}.');
        }
        await _db.into(_db.stockDays).insert(StockDaysCompanion.insert(
              id: newId(),
              flavorId: entry.key,
              businessDate: date,
              producedQty: Value(entry.value),
              deviceId: deviceId,
              createdAt: now,
            ));
      }
      await _db.into(_db.auditLog).insert(AuditLogCompanion.insert(
            id: newId(),
            userId: Value(actor.id),
            action: 'add_production',
            entity: 'stock_days',
            detail: Value(jsonEncode(Map.fromEntries(entries))),
            createdAt: now,
          ));
    });
  }

  /// Semua rasa dalam urutan menu, termasuk yang nonaktif.
  Future<List<FlavorName>> flavorNames() async {
    final rows = await (_db.select(_db.flavors).join([
      innerJoin(
          _db.products, _db.products.id.equalsExp(_db.flavors.productId)),
    ])
          ..orderBy([
            OrderingTerm.asc(_db.products.sortOrder),
            OrderingTerm.asc(_db.flavors.sortOrder),
          ]))
        .get();
    return [
      for (final row in rows)
        (
          flavorId: row.readTable(_db.flavors).id,
          name: flavorLabel(row.readTable(_db.products).name,
              row.readTable(_db.flavors).name),
        ),
    ];
  }

  /// Rasa yang diproduksi pada [businessDate] (setelah koreksi), yang sisanya
  /// harus dihitung saat tutup shift.
  Future<List<FlavorName>> producedFlavors(String businessDate) async {
    final stock = await levels(businessDate);
    return [
      for (final flavor in await flavorNames())
        if (stock[flavor.flavorId]!.produced > 0) flavor,
    ];
  }

  /// Mencatat sisa akhir hari: satu entri baru per rasa, termasuk yang 0.
  /// Hanya catatan, tidak mengubah stok tersedia. Dipanggil di dalam
  /// transaksi tutup shift.
  Future<void> addLeftovers({
    required String businessDate,
    required Map<String, int> leftovers,
  }) async {
    final expected = await producedFlavors(businessDate);
    for (final (:flavorId, :name) in expected) {
      final qty = leftovers[flavorId];
      if (qty == null) throw AppException('Sisa $name belum diisi.');
      if (qty < 0) throw AppException('Sisa $name tidak boleh minus.');
    }
    final expectedIds = {for (final f in expected) f.flavorId};
    for (final flavorId in leftovers.keys) {
      if (!expectedIds.contains(flavorId)) {
        throw AppException('${await _labelOf(flavorId)} tidak diproduksi hari '
            'itu, jadi sisanya tidak perlu diisi.');
      }
    }

    final deviceId = await SettingsRepository(_db).deviceId();
    for (final MapEntry(key: flavorId, value: qty) in leftovers.entries) {
      await _db.into(_db.stockDays).insert(StockDaysCompanion.insert(
            id: newId(),
            flavorId: flavorId,
            businessDate: businessDate,
            leftoverQty: Value(qty),
            deviceId: deviceId,
            createdAt: _now(),
          ));
    }
  }

  Future<String> _labelOf(String flavorId) async {
    for (final flavor in await flavorNames()) {
      if (flavor.flavorId == flavorId) return flavor.name;
    }
    throw const AppException('Rasa tidak ditemukan.');
  }

  /// Satu baris per rasa per tanggal yang ada catatannya. Rasa tanpa catatan
  /// tetap muncul sekali, dengan tanggal null dan jumlah 0.
  Selectable<QueryRow> _query(String from, String to) => _db.customSelect(
        '''
        SELECT f.id AS flavor_id, e.business_date AS business_date,
          COALESCE(SUM(e.produced), 0) AS produced,
          COALESCE(SUM(e.sold), 0) AS sold
        FROM flavors f
        LEFT JOIN (
          SELECT d.flavor_id, d.business_date,
            d.produced_qty AS produced, 0 AS sold
          FROM stock_days d
          WHERE d.business_date BETWEEN ?1 AND ?2
          UNION ALL
          SELECT x.flavor_id, s.business_date, 0, x.qty
          FROM sales s
          JOIN sale_items i ON i.sale_id = s.id
          JOIN sale_item_flavors x ON x.sale_item_id = i.id
          WHERE s.business_date BETWEEN ?1 AND ?2 AND s.status = 'completed'
        ) e ON e.flavor_id = f.id
        GROUP BY f.id, e.business_date
        ''',
        variables: [Variable.withString(from), Variable.withString(to)],
        readsFrom: {
          _db.flavors,
          _db.stockDays,
          _db.saleItemFlavors,
          _db.saleItems,
          _db.sales,
        },
      );

  Map<String, StockLevel> _read(List<QueryRow> rows) =>
      {for (final row in rows) row.read<String>('flavor_id'): _level(row)};

  StockLevel _level(QueryRow row) => StockLevel(
        produced: row.read<int>('produced'),
        sold: row.read<int>('sold'),
      );
}
