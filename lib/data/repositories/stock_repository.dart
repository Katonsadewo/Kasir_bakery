import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/app_exception.dart';
import '../../core/ids.dart';
import '../../core/time.dart';
import '../../domain/availability.dart';
import '../../domain/flavor_shape.dart';
import '../app_database.dart';
import 'auth_repository.dart';
import 'menu_repository.dart';
import 'settings_repository.dart';

/// Rasa beserta nama lengkapnya, misal "Topping Oreo".
typedef FlavorName = ({String flavorId, String name});

/// Stok yang sisanya harus dihitung. Sengaja tanpa angka stok, supaya kasir
/// menghitung sendiri.
typedef StockItemName = ({String stockItemId, String name});

/// Hasil hitung satu stok saat tutup shift.
class StockCount {
  const StockCount({
    required this.stockItemId,
    required this.name,
    required this.expected,
    required this.counted,
  });

  final String stockItemId;
  final String name;

  /// Sisa menurut aplikasi sesaat sebelum dihitung.
  final int expected;
  final int counted;

  int get difference => counted - expected;
}

/// Pergerakan satu stok pada satu tanggal bisnis.
typedef StockMoves = ({
  int produced,
  int sold,
  int discarded,
  // Null bila hari itu tidak ada hitungan yang menyesuaikan stok.
  int? adjusted,
});

/// Nilai flavor_marks.status.
const _soldOut = 'sold_out';
const _available = 'available';

/// Stok dan tanda habis. Stok terbawa ke hari berikutnya; tanda habis hanya
/// berlaku satu hari.
class StockRepository {
  StockRepository(this._db, {int Function() clock = nowMs})
      : _now = clock,
        _menu = MenuRepository(_db);

  final AppDatabase _db;
  final int Function() _now;
  final MenuRepository _menu;

  /// Stok sekarang per id stok, dalam urutan tampil: stok induk dulu, lalu menu
  /// lain per kategori. [today] menentukan pergerakan hari mana yang dirinci.
  Stream<Map<String, StockLevel>> watchLevels(String today) =>
      _levels(today).watch().map(_read);

  Future<Map<String, StockLevel>> levels(String today) async =>
      _read(await _levels(today).get());

  /// Sisa per id stok di akhir hari sebelum [businessDate], untuk laporan.
  Future<Map<String, int>> openingOf(String businessDate) async => {
        for (final row in await _db.customSelect(
          "$_voided SELECT t.id, ${_net("< ?1")} AS opening FROM stock_items t",
          variables: [Variable.withString(businessDate)],
        ).get())
          row.read<String>('id'): row.read<int>('opening'),
      };

  /// Pergerakan per tanggal lalu per id stok, hanya yang ada catatannya. [from]
  /// dan [to] termasuk.
  Future<Map<String, Map<String, StockMoves>>> movesBetween(
      String from, String to) async {
    final rows = await _db.customSelect(
      '''
      SELECT stock_item_id, business_date, SUM(produced) AS produced,
        SUM(sold) AS sold, SUM(discarded) AS discarded,
        SUM(adjusted) AS adjusted
      FROM (
        SELECT stock_item_id, business_date, produced_qty AS produced,
          0 AS sold, discarded_qty AS discarded, adjustment_qty AS adjusted
        FROM stock_days
        WHERE business_date BETWEEN ?1 AND ?2
        UNION ALL
        SELECT x.stock_item_id, s.business_date, 0, x.qty, 0, NULL
        FROM sales s
        CROSS JOIN sale_items i ON i.sale_id = s.id
        CROSS JOIN sale_item_flavors x ON x.sale_item_id = i.id
        WHERE s.business_date BETWEEN ?1 AND ?2 AND s.status = 'completed'
          AND x.stock_item_id IS NOT NULL
      )
      GROUP BY stock_item_id, business_date
      ''',
      variables: [Variable.withString(from), Variable.withString(to)],
    ).get();
    final result = <String, Map<String, StockMoves>>{};
    for (final row in rows) {
      (result[row.read<String>('business_date')] ??=
          {})[row.read<String>('stock_item_id')] = (
        produced: row.read<int>('produced'),
        sold: row.read<int>('sold'),
        discarded: row.read<int>('discarded'),
        adjusted: row.readNullable<int>('adjusted'),
      );
    }
    return result;
  }

  /// Id rasa yang ditandai habis pada [businessDate].
  Stream<Set<String>> watchSoldOut(String businessDate) =>
      _soldOutQuery(businessDate).watch().map((ids) => ids.toSet());

  Future<Set<String>> soldOut(String businessDate) async =>
      (await _soldOutQuery(businessDate).get()).toSet();

  /// Aturan jual sekarang, langsung dari database. Tanda habisnya dari
  /// [businessDate].
  Future<Availability> availability(String businessDate) async => Availability(
        levels: await levels(businessDate),
        soldOut: await soldOut(businessDate),
        stockItemOf: (await _menu.load()).catalog.stockItemOf,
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

  /// Menolak catatan bertanggal sebelum stok mulai terbawa, karena tidak akan
  /// ikut dihitung. Hanya terjadi bila jam perangkat mundur.
  Future<void> requireDate(String date) async {
    final late = await (_db.select(_db.stockItems)
          ..where((t) => t.carryFrom.isBiggerThanValue(date))
          ..limit(1))
        .get();
    if (late.isNotEmpty) {
      throw const AppException('Tanggal perangkat lebih awal dari catatan '
          'stok. Periksa jam dan tanggal perangkat.');
    }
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

  /// Mencatat produksi hari ini sebagai entri baru per id stok. Angka minus
  /// adalah koreksi salah ketik; stok tidak pernah boleh jadi minus.
  Future<void> addProduction({
    required User actor,
    required Map<String, int> changes,
  }) {
    return _addEntries(
      actor: actor,
      action: 'add_production',
      changes: changes,
      check: (level, qty) {
        if (level.available + qty < 0) {
          throw AppException('Koreksi ${level.name} terlalu besar: '
              'sisa stok hanya ${level.available}.');
        }
      },
      entry: (entry, qty) => entry.copyWith(producedQty: Value(qty)),
    );
  }

  /// Mencatat donat yang dibuang hari ini per id stok; jumlahnya lebih dari 0
  /// dan tidak melebihi sisa.
  Future<void> discard({
    required User actor,
    required Map<String, int> quantities,
  }) {
    return _addEntries(
      actor: actor,
      action: 'discard_stock',
      changes: quantities,
      check: (level, qty) {
        if (qty < 0) throw const AppException('Jumlah dibuang harus lebih dari 0.');
        if (qty > level.available) {
          throw AppException('${level.name} yang dibuang melebihi sisa: '
              'sisa stok hanya ${level.available}.');
        }
      },
      entry: (entry, qty) => entry.copyWith(discardedQty: Value(qty)),
    );
  }

  /// Satu entri per stok yang jumlahnya bukan 0, semua atau tidak sama sekali.
  Future<void> _addEntries({
    required User actor,
    required String action,
    required Map<String, int> changes,
    required void Function(StockLevel level, int qty) check,
    required StockDaysCompanion Function(StockDaysCompanion entry, int qty)
        entry,
  }) {
    return _db.transaction(() async {
      final entries = changes.entries.where((e) => e.value != 0).toList();
      if (entries.isEmpty) {
        throw const AppException('Belum ada jumlah yang diisi.');
      }

      final now = _now();
      final date = businessDateOf(now);
      await requireDate(date);
      final current = await levels(date);
      final deviceId = await SettingsRepository(_db).deviceId();

      for (final MapEntry(key: id, value: qty) in entries) {
        final level = current[id];
        if (level == null) throw const AppException('Stok tidak ditemukan.');
        check(level, qty);
        await _db.into(_db.stockDays).insert(entry(
            StockDaysCompanion.insert(
              id: newId(),
              stockItemId: id,
              businessDate: date,
              deviceId: deviceId,
              createdAt: now,
            ),
            qty));
      }
      await _db.into(_db.auditLog).insert(AuditLogCompanion.insert(
            id: newId(),
            userId: Value(actor.id),
            action: action,
            entity: 'stock_days',
            detail: Value(jsonEncode(Map.fromEntries(entries))),
            createdAt: now,
          ));
    });
  }

  /// Semua rasa dalam urutan menu, termasuk yang nonaktif.
  Future<List<FlavorName>> flavorNames() async => [
        for (final f in (await _menu.load()).catalog.flavors.values)
          (flavorId: f.id, name: f.label),
      ];

  /// Stok yang wajib dihitung saat menutup [shift]: yang masih ada, atau yang
  /// bergerak selama shift itu (terjual walau kemudian divoid, atau ada
  /// catatan stok).
  Future<List<StockItemName>> itemsToCount(Shift shift) async => [
        for (final level in await _levelsToCount(shift))
          (stockItemId: level.stockItemId, name: level.name),
      ];

  Future<List<StockLevel>> _levelsToCount(Shift shift) async {
    final moved = {
      for (final row in await _db.customSelect(
        '''
        SELECT stock_item_id FROM stock_days WHERE created_at >= ?1
        UNION
        SELECT x.stock_item_id FROM sales s
        JOIN sale_items i ON i.sale_id = s.id
        JOIN sale_item_flavors x ON x.sale_item_id = i.id
        WHERE s.shift_id = ?2 AND x.stock_item_id IS NOT NULL
        ''',
        variables: [
          Variable.withInt(shift.openedAt),
          Variable.withString(shift.id),
        ],
      ).get())
        row.read<String>('stock_item_id'),
    };
    final current = await levels(businessDateOf(_now()));
    return [
      for (final level in current.values)
        if (level.available > 0 || moved.contains(level.stockItemId)) level,
    ];
  }

  /// Mencatat hitungan tutup shift beserta selisihnya, sehingga stok menjadi
  /// sama dengan [leftovers]. Tanggalnya hari ini, yaitu saat shift ditutup.
  /// Dipanggil di dalam transaksi tutup shift.
  Future<List<StockCount>> addCounts({
    required Shift shift,
    required Map<String, int> leftovers,
  }) async {
    final now = _now();
    final date = businessDateOf(now);
    await requireDate(date);
    final expected = await _levelsToCount(shift);
    final missing = [
      for (final level in expected)
        if (!leftovers.containsKey(level.stockItemId)) level.name,
    ];
    if (missing.isNotEmpty) {
      // Bisa juga karena stoknya bergerak setelah layar hitung dibuka.
      throw AppException('Sisa ${missing.join(', ')} belum diisi.');
    }
    final byId = {for (final level in expected) level.stockItemId: level};
    final all = await levels(date);
    for (final MapEntry(key: id, value: qty) in leftovers.entries) {
      final level = all[id];
      if (level == null) throw const AppException('Stok tidak ditemukan.');
      if (qty < 0) {
        throw AppException('Sisa ${level.name} tidak boleh minus.');
      }
      if (!byId.containsKey(id)) {
        throw AppException('${level.name} sudah habis sebelum shift ini, jadi '
            'sisanya tidak perlu diisi.');
      }
    }

    final deviceId = await SettingsRepository(_db).deviceId();
    final counts = [
      for (final level in expected)
        StockCount(
          stockItemId: level.stockItemId,
          name: level.name,
          expected: level.available,
          counted: leftovers[level.stockItemId]!,
        ),
    ];
    for (final count in counts) {
      await _db.into(_db.stockDays).insert(StockDaysCompanion.insert(
            id: newId(),
            stockItemId: count.stockItemId,
            businessDate: date,
            leftoverQty: Value(count.counted),
            adjustmentQty: Value(count.difference),
            deviceId: deviceId,
            createdAt: now,
          ));
    }
    return counts;
  }

  /// Pcs yang divoid per stok dan tanggal; jumlahnya sedikit. CROSS JOIN supaya
  /// SQLite selalu mulai dari transaksi yang divoid.
  static const _voided = '''
    WITH voided AS MATERIALIZED (
      SELECT x.stock_item_id, x.business_date, SUM(x.qty) AS qty
      FROM sales s
      CROSS JOIN sale_items i ON i.sale_id = s.id
      CROSS JOIN sale_item_flavors x ON x.sale_item_id = i.id
      WHERE s.status = 'voided'
      GROUP BY x.stock_item_id, x.business_date
    )
  ''';

  /// Syarat tanggal untuk stok t: [dates] (misal "= ?1"), tanpa catatan
  /// sebelum stock_items.carry_from.
  static String _in(String dates) => "stock_item_id = t.id "
      "AND business_date >= COALESCE(t.carry_from, '') "
      'AND business_date $dates';

  /// Semua yang terjual dikurangi yang divoid. Dihitung begini supaya cukup
  /// membaca idx_sif_stock_date, bukan menggabungkan semua transaksi.
  static String _sold(String dates) =>
      '(SELECT COALESCE(SUM(qty), 0) FROM sale_item_flavors '
      'WHERE ${_in(dates)}) - '
      '(SELECT COALESCE(SUM(qty), 0) FROM voided WHERE ${_in(dates)})';

  static String _entries(String amount, String dates) =>
      '(SELECT COALESCE(SUM($amount), 0) FROM stock_days WHERE ${_in(dates)})';

  static String _net(String dates) =>
      '${_entries('produced_qty - discarded_qty + COALESCE(adjustment_qty, 0)', dates)}'
      ' - (${_sold(dates)})';

  /// Stok tersedia dihitung dari semua tanggal, juga yang lebih baru dari
  /// [today], supaya jam perangkat yang pernah salah tidak membuang catatan.
  /// Terjual memakai salinan stok di transaksi, bukan menu sekarang.
  Selectable<QueryRow> _levels(String today) => _db.customSelect(
        '''
        $_voided
        SELECT t.id, t.name, f.id AS flavor_id,
          c.id AS category_id, c.name AS category_name, c.shape,
          f.id IS NOT NULL AND c.stock_item_id IS NOT NULL AS is_retired,
          c.is_active AND (f.id IS NULL
            OR (c.stock_item_id IS NULL AND p.is_active AND f.is_active))
            AS on_sale,
          ${_net(">= ''")} AS available,
          ${_entries('produced_qty', '= ?1')} AS produced,
          ${_entries('discarded_qty', '= ?1')} AS discarded,
          ${_entries('adjustment_qty', '= ?1')} AS adjusted,
          ${_sold('= ?1')} AS sold
        FROM stock_items t
        LEFT JOIN flavors f ON f.stock_item_id = t.id
        LEFT JOIN products p ON p.id = f.product_id
        LEFT JOIN categories c
          ON c.id = p.category_id OR (f.id IS NULL AND c.stock_item_id = t.id)
        ORDER BY f.id IS NOT NULL, c.sort_order, p.sort_order, f.sort_order,
          t.rowid
        ''',
        variables: [Variable.withString(today)],
        readsFrom: {
          _db.stockItems,
          _db.stockDays,
          _db.saleItemFlavors,
          _db.saleItems,
          _db.sales,
          _db.flavors,
          _db.products,
          _db.categories,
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
      {for (final row in rows) row.read<String>('id'): _level(row)};

  StockLevel _level(QueryRow row) {
    final produced = row.read<int>('produced');
    final sold = row.read<int>('sold');
    final discarded = row.read<int>('discarded');
    final adjusted = row.read<int>('adjusted');
    return StockLevel(
      stockItemId: row.read<String>('id'),
      name: row.read<String>('name'),
      carried: row.read<int>('available') -
          (produced - sold - discarded + adjusted),
      produced: produced,
      sold: sold,
      discarded: discarded,
      adjusted: adjusted,
      flavorId: row.readNullable<String>('flavor_id'),
      categoryId: row.readNullable<String>('category_id') ?? '',
      categoryName: row.readNullable<String>('category_name') ?? '',
      shape: FlavorShape.parse(row.readNullable<String>('shape')),
      isRetired: row.read<bool>('is_retired'),
      onSale: row.readNullable<bool>('on_sale') ?? false,
    );
  }
}
