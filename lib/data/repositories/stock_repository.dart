import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/app_exception.dart';
import '../../core/ids.dart';
import '../../core/time.dart';
import '../../domain/availability.dart';
import '../../domain/cart.dart';
import '../app_database.dart';
import 'auth_repository.dart';
import 'settings_repository.dart';

/// Rasa beserta nama lengkapnya, misal "Topping Oreo".
typedef FlavorName = ({String flavorId, String name});

/// Stok induk yang sisanya harus dihitung. Sengaja tanpa angka stok, supaya
/// kasir menghitung sendiri.
typedef StockItemName = ({String stockItemId, String name});

/// Nilai flavor_marks.status.
const _soldOut = 'sold_out';
const _available = 'available';

/// Stok per induk dan tanda habis untuk satu hari bisnis. Setiap hari mulai
/// dari 0 dan tanpa tanda habis.
class StockRepository {
  StockRepository(this._db, {int Function() clock = nowMs}) : _now = clock;

  final AppDatabase _db;
  final int Function() _now;

  /// Per id stok induk, dalam urutan tampil.
  Stream<Map<String, StockLevel>> watchLevels(String businessDate) =>
      _query(businessDate, businessDate).watch().map(_read);

  Future<Map<String, StockLevel>> levels(String businessDate) async =>
      _read(await _query(businessDate, businessDate).get());

  /// Stok per tanggal lalu per id stok induk, hanya yang ada catatannya.
  /// [from] dan [to] termasuk.
  Future<Map<String, Map<String, StockLevel>>> levelsBetween(
      String from, String to) async {
    final result = <String, Map<String, StockLevel>>{};
    for (final row in await _query(from, to).get()) {
      final date = row.readNullable<String>('business_date');
      if (date == null) continue;
      (result[date] ??= {})[row.read<String>('stock_item_id')] = _level(row);
    }
    return result;
  }

  /// Id rasa yang ditandai habis pada [businessDate].
  Stream<Set<String>> watchSoldOut(String businessDate) =>
      _soldOutQuery(businessDate).watch().map((ids) => ids.toSet());

  Future<Set<String>> soldOut(String businessDate) async =>
      (await _soldOutQuery(businessDate).get()).toSet();

  /// Id jenis satuan -> id stok induknya, termasuk jenis nonaktif.
  Future<Map<String, String>> stockItemOf() async => {
        for (final p in await (_db.select(_db.products)
              ..where((t) => t.stockItemId.isNotNull()))
            .get())
          p.id: p.stockItemId!,
      };

  /// Aturan jual untuk [businessDate], langsung dari database.
  Future<Availability> availability(String businessDate) async => Availability(
        levels: await levels(businessDate),
        soldOut: await soldOut(businessDate),
        stockItemOf: await stockItemOf(),
      );

  /// Menandai rasa habis untuk hari ini, atau membatalkannya. Besok tandanya
  /// hilang sendiri. Boleh oleh pengguna aktif mana pun, di perangkat kasir
  /// maupun stok. Tidak mencatat apa pun bila statusnya sudah begitu.
  Future<void> setFlavorSoldOut({
    required User actor,
    required String flavorId,
    required bool soldOut,
  }) {
    return _db.transaction(() async {
      final user = await AuthRepository(_db).requireActive(actor.id);
      final name = [
        for (final f in await flavorNames())
          if (f.flavorId == flavorId) f.name,
      ].firstOrNull;
      if (name == null) throw const AppException('Rasa tidak ditemukan.');

      final now = _now();
      final date = businessDateOf(now);
      if ((await this.soldOut(date)).contains(flavorId) == soldOut) return;

      final deviceId = await SettingsRepository(_db).deviceId();
      await _db.into(_db.flavorMarks).insert(FlavorMarksCompanion.insert(
            id: newId(),
            flavorId: flavorId,
            businessDate: date,
            status: soldOut ? _soldOut : _available,
            userId: user.id,
            deviceId: deviceId,
            createdAt: now,
          ));
      await _db.into(_db.auditLog).insert(AuditLogCompanion.insert(
            id: newId(),
            userId: Value(user.id),
            action: soldOut ? 'mark_sold_out' : 'mark_available',
            entity: 'flavors',
            entityId: Value(flavorId),
            detail: Value(jsonEncode({
              'name': name,
              'business_date': date,
              'device_id': deviceId,
            })),
            createdAt: now,
          ));
    });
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

  /// Mencatat produksi hari ini sebagai entri baru per id stok induk. Angka
  /// minus adalah koreksi salah ketik; stok tidak pernah boleh jadi minus.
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
        if (level == null) throw const AppException('Stok tidak ditemukan.');
        if (level.available + entry.value < 0) {
          throw AppException('Koreksi ${level.name} terlalu besar: '
              'sisa stok hanya ${level.available}.');
        }
        await _db.into(_db.stockDays).insert(StockDaysCompanion.insert(
              id: newId(),
              stockItemId: entry.key,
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

  /// Stok induk yang diproduksi pada [businessDate] (setelah koreksi), yang
  /// sisanya harus dihitung saat tutup shift.
  Future<List<StockItemName>> producedItems(String businessDate) async => [
        for (final level in (await levels(businessDate)).values)
          if (level.produced > 0)
            (stockItemId: level.stockItemId, name: level.name),
      ];

  /// Mencatat sisa akhir hari: satu entri baru per stok induk, termasuk yang 0.
  /// Hanya catatan, tidak mengubah stok tersedia. Dipanggil di dalam
  /// transaksi tutup shift.
  Future<void> addLeftovers({
    required String businessDate,
    required Map<String, int> leftovers,
  }) async {
    final expected = await producedItems(businessDate);
    for (final (:stockItemId, :name) in expected) {
      final qty = leftovers[stockItemId];
      if (qty == null) throw AppException('Sisa $name belum diisi.');
      if (qty < 0) throw AppException('Sisa $name tidak boleh minus.');
    }
    final expectedIds = {for (final item in expected) item.stockItemId};
    final all = await levels(businessDate);
    for (final id in leftovers.keys) {
      if (!expectedIds.contains(id)) {
        throw AppException(all[id] == null
            ? 'Stok tidak ditemukan.'
            : '${all[id]!.name} tidak diproduksi hari itu, jadi sisanya '
                'tidak perlu diisi.');
      }
    }

    final deviceId = await SettingsRepository(_db).deviceId();
    for (final MapEntry(key: stockItemId, value: qty) in leftovers.entries) {
      await _db.into(_db.stockDays).insert(StockDaysCompanion.insert(
            id: newId(),
            stockItemId: stockItemId,
            businessDate: businessDate,
            leftoverQty: Value(qty),
            deviceId: deviceId,
            createdAt: _now(),
          ));
    }
  }

  /// Satu baris per stok induk per tanggal yang ada catatannya. Induk tanpa
  /// catatan tetap muncul sekali, dengan tanggal null dan jumlah 0. Terjual
  /// memakai salinan stok induk di transaksi, bukan menu sekarang.
  Selectable<QueryRow> _query(String from, String to) => _db.customSelect(
        '''
        SELECT t.id AS stock_item_id, t.name AS name,
          e.business_date AS business_date,
          COALESCE(SUM(e.produced), 0) AS produced,
          COALESCE(SUM(e.sold), 0) AS sold
        FROM stock_items t
        LEFT JOIN (
          SELECT d.stock_item_id, d.business_date,
            d.produced_qty AS produced, 0 AS sold
          FROM stock_days d
          WHERE d.business_date BETWEEN ?1 AND ?2
          UNION ALL
          SELECT x.stock_item_id, s.business_date, 0, x.qty
          FROM sales s
          JOIN sale_items i ON i.sale_id = s.id
          JOIN sale_item_flavors x ON x.sale_item_id = i.id
          WHERE s.business_date BETWEEN ?1 AND ?2 AND s.status = 'completed'
        ) e ON e.stock_item_id = t.id
        GROUP BY t.id, e.business_date
        ORDER BY e.business_date, t.sort_order
        ''',
        variables: [Variable.withString(from), Variable.withString(to)],
        readsFrom: {
          _db.stockItems,
          _db.stockDays,
          _db.saleItemFlavors,
          _db.saleItems,
          _db.sales,
        },
      );

  /// Entri terbaru tiap rasa; rowid menentukan bila waktunya sama persis.
  Selectable<String> _soldOutQuery(String businessDate) => _db.customSelect(
        '''
        SELECT flavor_id FROM (
          SELECT flavor_id, status, ROW_NUMBER() OVER (
            PARTITION BY flavor_id ORDER BY created_at DESC, rowid DESC) AS n
          FROM flavor_marks
          WHERE business_date = ?1
        )
        WHERE n = 1 AND status = '$_soldOut'
        ''',
        variables: [Variable.withString(businessDate)],
        readsFrom: {_db.flavorMarks},
      ).map((row) => row.read<String>('flavor_id'));

  Map<String, StockLevel> _read(List<QueryRow> rows) =>
      {
        for (final row in rows) row.read<String>('stock_item_id'): _level(row),
      };

  StockLevel _level(QueryRow row) => StockLevel(
        stockItemId: row.read<String>('stock_item_id'),
        name: row.read<String>('name'),
        produced: row.read<int>('produced'),
        sold: row.read<int>('sold'),
      );
}
