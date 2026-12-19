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

/// Stok per rasa untuk satu hari bisnis. Setiap hari mulai dari 0.
class StockRepository {
  StockRepository(this._db, {int Function() clock = nowMs}) : _now = clock;

  final AppDatabase _db;
  final int Function() _now;

  Stream<Map<String, StockLevel>> watchLevels(String businessDate) =>
      _query(businessDate).watch().map(_read);

  Future<Map<String, StockLevel>> levels(String businessDate) async =>
      _read(await _query(businessDate).get());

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

  Future<String> _labelOf(String flavorId) async {
    final row = await (_db.select(_db.flavors).join([
      innerJoin(
          _db.products, _db.products.id.equalsExp(_db.flavors.productId)),
    ])
          ..where(_db.flavors.id.equals(flavorId)))
        .getSingle();
    return flavorLabel(
        row.readTable(_db.products).name, row.readTable(_db.flavors).name);
  }

  Selectable<QueryRow> _query(String businessDate) => _db.customSelect(
        '''
        SELECT f.id AS flavor_id,
          COALESCE((SELECT SUM(d.produced_qty) FROM stock_days d
            WHERE d.flavor_id = f.id AND d.business_date = ?1), 0) AS produced,
          COALESCE((SELECT SUM(x.qty) FROM sale_item_flavors x
            JOIN sale_items i ON i.id = x.sale_item_id
            JOIN sales s ON s.id = i.sale_id
            WHERE x.flavor_id = f.id AND s.business_date = ?1
              AND s.status = 'completed'), 0) AS sold
        FROM flavors f
        ''',
        variables: [Variable.withString(businessDate)],
        readsFrom: {
          _db.flavors,
          _db.stockDays,
          _db.saleItemFlavors,
          _db.saleItems,
          _db.sales,
        },
      );

  Map<String, StockLevel> _read(List<QueryRow> rows) => {
        for (final row in rows)
          row.read<String>('flavor_id'): StockLevel(
            produced: row.read<int>('produced'),
            sold: row.read<int>('sold'),
          ),
      };
}
