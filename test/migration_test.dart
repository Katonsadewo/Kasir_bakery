import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:excel_community/excel_community.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/ids.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/export/report_excel.dart';
import 'package:kasir_donat/data/migrations.dart';
import 'package:kasir_donat/data/repositories/auth_repository.dart';
import 'package:kasir_donat/data/repositories/menu_repository.dart';
import 'package:kasir_donat/data/repositories/report_repository.dart';
import 'package:kasir_donat/data/repositories/sales_repository.dart';
import 'package:kasir_donat/data/repositories/settings_repository.dart';
import 'package:kasir_donat/data/repositories/shift_repository.dart';
import 'package:kasir_donat/data/repositories/stock_repository.dart';
import 'package:kasir_donat/data/seed.dart';
import 'package:kasir_donat/domain/cart.dart';
import 'package:kasir_donat/domain/flavor_shape.dart';
import 'package:kasir_donat/domain/menu.dart';
import 'package:kasir_donat/domain/report_period.dart';

import 'helpers.dart';

/// Saat migrasi dijalankan: 2026-12-19 12.00 WIB.
int migrationTime() => wib(19, 12);

/// Membuka berkas tanpa migrasi. Berkas baru diisi [sql] dan menjadi versi
/// [schemaVersion].
class RawDb extends GeneratedDatabase {
  RawDb(File file, {this.sql, this.schemaVersion = 1})
      : super(NativeDatabase(file));

  final String? sql;

  @override
  final int schemaVersion;

  @override
  Iterable<TableInfo> get allTables => const [];

  @override
  MigrationStrategy get migration =>
      MigrationStrategy(onCreate: (_) => customStatement(sql!));
}

/// Aplikasi mati tepat setelah migrasi di-commit, sebelum Drift menulis versi.
class KilledDb extends AppDatabase {
  KilledDb(super.e) : super(clock: migrationTime);

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onUpgrade: (m, from, to) async {
          await super.migration.onUpgrade(m, from, to);
          throw StateError('mati');
        },
      );
}

/// Aplikasi mati di antara dua langkah, tepat setelah versi [last].
class KilledAfterDb extends AppDatabase {
  KilledAfterDb(super.e, this.last) : super(clock: migrationTime);

  final int last;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onUpgrade: (m, from, to) async {
          if (from < 2 && last >= 2) await migrateToV2(this);
          if (from < 3 && last >= 3) await migrateToV3(this);
          if (from < 4 && last >= 4) await migrateToV4(this);
          if (from < 5 && last >= 5) {
            await migrateToV5(this, today: '2026-12-19');
          }
          throw StateError('mati');
        },
      );
}

void main() {
  late Directory dir;
  late File file;
  final v1Sql = File('test/fixtures/kasir_v1.sql').readAsStringSync();
  final v2Sql = File('test/fixtures/kasir_v2.sql').readAsStringSync();
  final v5Sql = File('test/fixtures/kasir_v5.sql').readAsStringSync();
  final v4Sql = File('test/fixtures/kasir_v4.sql').readAsStringSync();
  final v3Sql = File('test/fixtures/kasir_v3.sql').readAsStringSync();
  final donat = menuId('stock', 'Donat');
  final bomboloni = menuId('stock', 'Bomboloni');

  setUpAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = true);
  tearDownAll(() => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);
  setUp(() {
    dir = Directory.systemTemp.createTempSync('kasir_migrasi');
    file = File('${dir.path}/kasir.sqlite');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<List<Map<String, Object?>>> select(
          GeneratedDatabase db, String sql) async =>
      [for (final row in await db.customSelect(sql).get()) row.data];

  // Kolom dan baris yang sudah ada sebelum versi 5.
  const stockDayRows = 'SELECT rowid AS r, id, stock_item_id, business_date, '
      'produced_qty, leftover_qty, device_id, created_at FROM stock_days '
      'ORDER BY rowid';
  const stockItemRows = 'SELECT t.rowid AS r, t.id, t.name, t.is_active, '
      't.sort_order, t.created_at, t.updated_at FROM stock_items t '
      'ORDER BY t.rowid LIMIT 2';

  /// Semua yang tidak boleh berubah oleh migrasi.
  Future<Map<String, Object>> contents(GeneratedDatabase db) async => {
        for (final (table, columns) in [
          ('sales', '*'),
          ('sale_items', '*'),
          (
            'sale_item_flavors',
            'id, sale_item_id, flavor_id, flavor_name, qty'
          ),
          ('payments', '*'),
          ('shifts', '*'),
          ('users', '*'),
          (
            'flavors',
            'id, product_id, name, is_active, sort_order, created_at, '
                'updated_at'
          ),
          ('bundle_items', '*'),
          ('audit_log', '*'),
          ('app_settings', '*'),
          (
            'products',
            'id, kind, photo_path, is_active, sort_order, created_at, '
                'updated_at'
          ),
          ("(SELECT rowid, * FROM products WHERE kind = 'bundle')",
              'id, name, price'),
        ])
          table: await select(
              db, 'SELECT rowid AS r, $columns FROM $table ORDER BY rowid'),
      };

  /// Nama lengkap sub kategori, dan harga satuan tiap rasa, di versi mana pun.
  Future<(Map<Object?, Object?>, Map<Object?, Object?>)> namesAndPrices(
      GeneratedDatabase db) async {
    if (db is AppDatabase) {
      final menu = await MenuRepository(db).load();
      return (
        {for (final s in menu.singles) s.product.id: s.fullName},
        {
          for (final s in menu.singles)
            for (final f in s.flavors) f.id: f.price,
        },
      );
    }
    return (
      {
        for (final row in await select(
            db, "SELECT id, name FROM products WHERE kind = 'single'"))
          row['id']: row['name'],
      },
      {
        for (final row in await select(db,
            'SELECT f.id, p.price FROM flavors f '
            'JOIN products p ON p.id = f.product_id'))
          row['id']: row['price'],
      },
    );
  }

  /// Membuat berkas versi lama dan mengembalikan isinya.
  Future<Map<String, Object>> create(int version, String sql,
      {List<String> changes = const []}) async {
    final db = RawDb(file, sql: sql, schemaVersion: version);
    for (final change in changes) {
      await db.customStatement(change);
    }
    final before = await contents(db);
    await db.close();
    return before;
  }

  Future<Map<String, Object>> createV1(
          {String? sql, List<String> changes = const []}) =>
      create(1, sql ?? v1Sql, changes: changes);

  Future<T> withRaw<T>(Future<T> Function(RawDb db) action,
      {int version = 1}) async {
    final db = RawDb(file, schemaVersion: version);
    final result = await action(db);
    await db.close();
    return result;
  }

  /// Versi berkas dibaca tanpa Drift: RawDb sendiri menulis versinya.
  int versionOfFile() =>
      ByteData.sublistView(file.readAsBytesSync(), 60, 64).getUint32(0);

  Future<AppDatabase> migrate() async {
    final db = AppDatabase(NativeDatabase(file), clock: migrationTime);
    addTearDown(db.close);
    await db.customSelect('SELECT 1').get();
    return db;
  }

  Future<List<Object>> stockDays(AppDatabase db) async => [
        for (final d in await (db.select(db.stockDays)
              ..orderBy([(t) => OrderingTerm.asc(t.rowId)]))
            .get())
          (
            d.businessDate,
            d.stockItemId == donat ? 'Donat' : 'Bomboloni',
            d.producedQty,
            d.leftoverQty,
          ),
      ];

  const expectedStock = [
    ('2026-12-18', 'Donat', 20, null),
    ('2026-12-18', 'Donat', 20, null),
    ('2026-12-18', 'Donat', 10, null),
    ('2026-12-18', 'Bomboloni', 10, null),
    ('2026-12-18', 'Donat', -2, null),
    ('2026-12-18', 'Bomboloni', 5, null),
    ('2026-12-19', 'Donat', 10, null),
    ('2026-12-19', 'Bomboloni', 6, null),
    // Hitungan ketiga hari itu: 11 + 13 + 8 dan 7 + 4.
    ('2026-12-18', 'Donat', 0, 32),
    ('2026-12-18', 'Bomboloni', 0, 11),
  ];

  Future<void> expectMigrated(AppDatabase db,
      {List<Object> stock = expectedStock}) async {
    expect(await stockDays(db), unorderedEquals(stock));
    expect(await select(db, 'PRAGMA foreign_key_check'), isEmpty);
    expect(await select(db, 'PRAGMA integrity_check'), [
      {'integrity_check': 'ok'}
    ]);
    expect((await select(db, 'PRAGMA foreign_keys')).single.values.single, 1);
    expect((await select(db, 'PRAGMA user_version')).single.values.single, 6);
  }

  test('semua transaksi dan data lain tetap sama, stok pindah ke induknya',
      () async {
    final before = await createV1();
    expect(before['sales'], hasLength(6));
    expect((before['sales']! as List).map((s) => (s as Map)['status']).toSet(),
        {'completed', 'voided'});
    expect(versionOfFile(), 1);
    final (names, prices) = await withRaw(namesAndPrices);

    final db = await migrate();
    expect(await contents(db), before);
    final (newNames, newPrices) = await namesAndPrices(db);
    expect(newNames, names);
    expect(newPrices, prices);
    expect(prices, hasLength(21));
    await expectMigrated(db);

    // Salinan stok induk di setiap baris transaksi.
    final items = {
      for (final f in await db.select(db.saleItemFlavors).get())
        f.flavorName: f.stockItemId,
    };
    expect(items, {
      'Topping Oreo': donat,
      'Klasik Original': donat,
      'Topping Keju': donat,
      'Bomboloni Classic Vanila': bomboloni,
      'Bomboloni Premium Lotus': bomboloni,
    });
  });

  test('produksi dan koreksi mempertahankan id, perangkat, dan waktu',
      () async {
    await createV1();
    const columns = 'rowid AS r, id, business_date, produced_qty, device_id, '
        'created_at';
    final (before, lastCount) = await withRaw((db) async => (
          await select(db,
              'SELECT $columns FROM stock_days WHERE leftover_qty IS NULL '
              'ORDER BY rowid'),
          await select(db,
              'SELECT DISTINCT device_id, MAX(created_at) AS created_at '
              'FROM stock_days WHERE leftover_qty IS NOT NULL'),
        ));
    final db = await migrate();
    expect(
        await select(db,
            'SELECT $columns FROM stock_days WHERE leftover_qty IS NULL '
            'ORDER BY rowid'),
        before);
    expect(
        await select(db,
            'SELECT DISTINCT device_id, created_at FROM stock_days '
            'WHERE leftover_qty IS NOT NULL'),
        lastCount);
  });

  for (final (version, sql) in [
    (1, v1Sql),
    (2, v2Sql),
    (3, v3Sql),
    (4, v4Sql),
    (5, v5Sql),
  ]) {
    test('skema dari versi $version sama persis dengan instalasi baru',
        () async {
      await create(version, sql);
      final migrated = await migrate();
      final fresh = AppDatabase(NativeDatabase.memory());
      addTearDown(fresh.close);

      const schema = 'SELECT type, name, tbl_name, sql FROM sqlite_master '
          'ORDER BY type, name';
      expect(await select(migrated, schema), await select(fresh, schema));
      for (final table in fresh.allTables) {
        for (final pragma in ['table_info', 'foreign_key_list', 'index_list']) {
          final sql = 'PRAGMA $pragma(${table.actualTableName})';
          // Nomor urut indeks mengikuti urutan pembuatan, bukan bagian skema.
          Future<Set<String>> read(AppDatabase db) async =>
              {
                for (final row in await select(db, sql))
                  '${{...row}..remove('seq')}',
              };
          expect(await read(migrated), await read(fresh), reason: sql);
        }
      }
      // Di contoh versi 5 kategori Donat sudah berganti nama.
      final name = version == 5 ? '' : 'name, ';
      final items = 'SELECT id, ${name}is_active, sort_order FROM stock_items '
          "WHERE id IN ('$donat', '$bomboloni') "
          'ORDER BY sort_order';
      expect(await select(migrated, items), await select(fresh, items));
      for (final sql in [
        'SELECT id, ${name}stock_item_id, separate_tabs, shape, is_active, '
            'sort_order FROM categories ORDER BY rowid',
        'SELECT id, category_id, name FROM products ORDER BY rowid',
        'SELECT id, color FROM flavors ORDER BY rowid',
      ]) {
        // Versi 2 contoh berisi menu tambahan di urutan terakhir.
        final expected = await select(fresh, sql);
        expect((await select(migrated, sql)).take(expected.length), expected);
      }
    });
  }

  test('id menu acak dari versi paling awal, nama diubah, dan jenis nonaktif',
      () async {
    // Id menu awal adalah UUID v5; diganti acak di seluruh isi berkas.
    final ids = <String, String>{};
    final random = v1Sql.replaceAllMapped(
        RegExp('[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[0-9a-f]{4}-[0-9a-f]{12}'),
        (m) => ids[m[0]!] ??= newId());
    expect(ids, hasLength(4 + 12 + 21));
    final before = await createV1(sql: random, changes: [
      "UPDATE products SET is_active = 0 WHERE name = 'Bomboloni Premium'",
      "UPDATE products SET name = 'Spesial' WHERE name = 'Donat Klasik'",
    ]);

    final db = await migrate();
    expect(await contents(db), before);
    await expectMigrated(db);
    expect({
      for (final p in await db.select(db.products).get())
        if (p.kind == 'single') p.name: p.categoryId,
    }, {
      'Spesial': menuId('category', 'Donat'),
      'Topping': menuId('category', 'Donat'),
      'Classic': menuId('category', 'Bomboloni'),
      'Premium': menuId('category', 'Bomboloni'),
    });
    // Warnanya dicocokkan lewat nama.
    for (final f in await db.select(db.flavors).get()) {
      expect(f.color, seedFlavorColors[f.name], reason: f.name);
    }
  });

  test('database versi 1 tanpa transaksi dan tanpa stok', () async {
    await createV1(changes: [
      for (final table in [
        'payments',
        'sale_item_flavors',
        'sale_items',
        'sales',
        'stock_days',
      ])
        'DELETE FROM $table',
    ]);
    final db = await migrate();
    expect(await stockDays(db), isEmpty);
    expect(await select(db, 'PRAGMA foreign_key_check'), isEmpty);
  });

  test('gagal di tengah: berkas tetap versi 1 utuh dan bisa diulang', () async {
    final before = await createV1(
        // Nama yang dipakai langkah terakhir migrasi.
        changes: ['CREATE TABLE flavor_marks (x)']);
    final failed = AppDatabase(NativeDatabase(file), clock: migrationTime);
    await expectLater(failed.customSelect('SELECT 1').get(), throwsA(anything));
    await failed.close();
    expect(versionOfFile(), 1);

    await withRaw((db) async {
      expect(await contents(db), before);
      expect(await select(db, 'SELECT COUNT(*) AS n FROM stock_days'), [
        {'n': 22}
      ]);
      await db.customStatement('DROP TABLE flavor_marks');
    });
    final db = await migrate();
    expect(await contents(db), before);
    await expectMigrated(db);
  });

  test('mati setelah commit sebelum versi ditulis: tidak migrasi dua kali',
      () async {
    final before = await createV1();
    final killed = KilledDb(NativeDatabase(file));
    await expectLater(killed.customSelect('SELECT 1').get(), throwsA(anything));
    await killed.close();
    expect(versionOfFile(), 6);

    final db = await migrate();
    expect(await contents(db), before);
    await expectMigrated(db);
  });

  test('setelah migrasi: laporan, draf lama, dan penjualan berjalan', () async {
    await createV1();
    final db = await migrate();
    final now = wib(19, 12);
    final auth = AuthRepository(db, clock: () => now);
    final stock = StockRepository(db, clock: () => now);
    final owner =
        await auth.requireOwner((await db.select(db.users).get()).first.id);
    final reports = ReportRepository(db, clock: () => now);

    final day18 =
        await reports.daily(actor: owner, businessDate: '2026-12-18');
    // 27.000 + 44.000 + 52.000, tanpa yang divoid.
    expect((day18.total, day18.saleCount, day18.voidedCount), (123000, 3, 1));
    expect(
        day18.stock.map((s) => (
              s.name,
              s.level.produced,
              s.level.sold,
              s.level.available,
              s.counted,
              s.difference
            )),
        [
          ('Donat', 48, 14, 34, 32, -2),
          ('Bomboloni', 15, 3, 12, 11, -1),
        ]);

    final draft = (await SettingsRepository(db).cartDraft())!;
    expect((draft.pieces, draft.total, draft.note), (5, 43000, 'Kak Ayu'));
    final shift = await (db.select(db.shifts)
          ..where((t) => t.status.equals('open')))
        .getSingle();
    final cashier = await auth.requireActive(shift.userId);
    expect((await stock.levels('2026-12-19'))[donat]!.available, 8);
    await SalesRepository(db, clock: () => now).checkout(
        cashier: cashier, cart: draft, payment: const PaymentInput.qris());
    expect((await stock.levels('2026-12-19'))[donat]!.available, 3);
    await stock.setFlavorSoldOut(
        actor: cashier,
        flavorId: draft.lines.first.flavors.single.flavorId,
        soldOut: true);
    expect(await stock.soldOut('2026-12-19'), hasLength(1));
  });

  test('mati di antara langkah 2 dan 3: dilanjutkan dari versi 2', () async {
    final before = await createV1();
    final killed = KilledAfterDb(NativeDatabase(file), 2);
    await expectLater(killed.customSelect('SELECT 1').get(), throwsA(anything));
    await killed.close();
    expect(versionOfFile(), 2);

    final db = await migrate();
    expect(await contents(db), before);
    await expectMigrated(db);
  });

  group('dari versi 2', () {
    const stockV2 = [
      ('2026-12-18', 'Donat', 50, null),
      ('2026-12-18', 'Bomboloni', 20, null),
      ('2026-12-18', 'Donat', -2, null),
      ('2026-12-18', 'Donat', 0, 39),
      ('2026-12-18', 'Bomboloni', 0, 16),
      ('2026-12-19', 'Donat', 10, null),
      ('2026-12-19', 'Bomboloni', 6, null),
    ];
    const snapshots =
        'SELECT id, stock_item_id FROM sale_item_flavors ORDER BY rowid';
    const others = [
      stockDayRows,
      'SELECT rowid AS r, * FROM flavor_marks ORDER BY rowid',
      stockItemRows,
      snapshots,
    ];

    Future<List<Object>> otherRows(GeneratedDatabase db) async =>
        [for (final sql in others) await select(db, sql)];

    test('menu, transaksi, stok, dan tanda habis tetap sama', () async {
      final before = await create(2, v2Sql);
      final othersBefore = await withRaw(otherRows, version: 2);
      final (names, prices) = await withRaw(namesAndPrices, version: 2);
      final db = await migrate();
      expect(before['sales'], hasLength(5));
      expect(before['products'], hasLength(4 + 12 + 2));
      expect(await contents(db), before);
      expect(await otherRows(db), othersBefore);
      final (newNames, newPrices) = await namesAndPrices(db);
      expect(newNames, names);
      expect(newPrices, prices);
      await expectMigrated(db, stock: stockV2);

      final menu = await MenuRepository(db).load();
      expect({
        for (final c in menu.categories)
          c.category.name: [for (final s in c.singles) s.name],
      }, {
        'Donat': ['Klasik', 'Topping', 'Isi'],
        'Bomboloni': ['Classic', 'Premium', 'Mini'],
      });
      final isi = menu.categories.first.singles.last;
      expect(isi.flavors.map((f) => (f.name, f.color)), [
        ('Oreo', seedFlavorColors['Oreo']),
        ('Nanas', defaultFlavorColor),
      ]);
      // Premium nonaktif di berkas ini, begitu juga paket yang memakainya.
      expect(menu.forSale.tabs.map((t) => t.label),
          ['Klasik', 'Topping', 'Isi', 'Bomboloni']);
      expect(menu.forSale.bundles, hasLength(8));
      expect(await StockRepository(db).soldOut('2026-12-19'), hasLength(1));
    });

    test('laporan sama dan draf bisa dibayar', () async {
      await create(2, v2Sql);
      final db = await migrate();
      final now = wib(19, 12);
      final users = {for (final u in await db.select(db.users).get()) u.name: u};
      final day = await ReportRepository(db, clock: () => now)
          .daily(actor: users['Katon']!, businessDate: '2026-12-18');
      expect((day.total, day.saleCount, day.voidedTotal), (98000, 2, 25000));
      expect(day.stock.map((s) => (s.name, s.level.available, s.difference)),
          [('Donat', 40, -1), ('Bomboloni', 16, 0)]);
      expect(day.flavors.map((f) => (f.name, f.qty)), [
        ('Klasik Original', 3),
        ('Topping Oreo', 3),
        ('Isi Nanas', 2),
        ('Bomboloni Premium Lotus', 3),
        ('Bomboloni Mini Coklat', 1),
      ]);

      final draft = (await SettingsRepository(db).cartDraft())!;
      await SalesRepository(db, clock: () => now).checkout(
          cashier: users['Sari']!,
          cart: draft,
          payment: const PaymentInput.qris());
      final stock = await StockRepository(db).levels('2026-12-19');
      expect(stock[donat]!.available, 10 - 2 - 5);
    });

    test('gagal di tengah tetap versi 2 utuh; mati setelah commit aman',
        () async {
      // Nama sementara yang dipakai langkah terakhir.
      final before = await create(2, v2Sql,
          changes: ['CREATE TABLE new_sale_item_flavors (x)']);
      final failed = AppDatabase(NativeDatabase(file), clock: migrationTime);
      await expectLater(
          failed.customSelect('SELECT 1').get(), throwsA(anything));
      await failed.close();
      expect(versionOfFile(), 2);
      await withRaw(version: 2, (db) async {
        expect(await contents(db), before);
        await db.customStatement('DROP TABLE new_sale_item_flavors');
      });

      final killed = KilledDb(NativeDatabase(file));
      await expectLater(
          killed.customSelect('SELECT 1').get(), throwsA(anything));
      await killed.close();
      expect(versionOfFile(), 6);
      final db = await migrate();
      expect(await contents(db), before);
      await expectMigrated(db, stock: stockV2);
    });
  });

  group('dari versi 3', () {
    const stockV3 = [
      ('2026-12-18', 'Donat', 60, null),
      ('2026-12-18', 'Bomboloni', 20, null),
      ('2026-12-18', 'Donat', 0, 43),
      ('2026-12-18', 'Bomboloni', 0, 15),
      ('2026-12-19', 'Donat', 12, null),
      ('2026-12-19', 'Bomboloni', 6, null),
    ];

    /// Yang di versi 2 masih berubah, di sini harus utuh.
    Future<List<Object>> otherRows(GeneratedDatabase db) async => [
          await select(db, 'SELECT rowid AS r, * FROM flavor_marks ORDER BY rowid'),
          await select(
              db,
              'SELECT rowid AS r, id, name, stock_item_id, separate_tabs, '
              'is_active, sort_order, created_at, updated_at FROM categories '
              'ORDER BY rowid'),
          await select(db, stockDayRows),
          await select(db, stockItemRows),
          await select(db,
              'SELECT id, stock_item_id FROM sale_item_flavors ORDER BY rowid'),
          await select(db, 'SELECT id, color FROM flavors ORDER BY rowid'),
        ];

    test('harga pindah ke rasa, nama menjadi pendek, sisanya tetap sama',
        () async {
      final before = await create(3, v3Sql);
      final othersBefore = await withRaw(otherRows, version: 3);
      final (names, prices) = await withRaw(namesAndPrices, version: 3);
      final db = await migrate();
      expect(before['sales'], hasLength(4));
      expect(await contents(db), before);
      expect(await otherRows(db), othersBefore);
      await expectMigrated(db, stock: stockV3);
      final (newNames, newPrices) = await namesAndPrices(db);
      expect(newNames, names);
      expect(newPrices, prices);

      final menu = await MenuRepository(db).load();
      expect({
        for (final c in menu.categories)
          c.category.name: {
            for (final s in c.singles)
              s.name: {for (final f in s.flavors) f.price},
          },
      }, {
        'Donat': {
          'Klasik': {6000},
          'Topping': {9500},
          'Isi': {8000},
        },
        'Bomboloni': {
          'Classic': {10000},
          'Premium': {12000},
          'Mini': {5000},
        },
        'Saltbread': {
          'Saltbread': {15000},
          'Manis': {17000},
        },
        'Cheese Cake': {
          'Cheese Cake': {35000},
        },
      });
      expect(menu.singles.map((s) => s.product.price), everyElement(isNull));
      // Premium, Meses mint, dan Cheese Cake berhenti dijual di berkas ini.
      expect(menu.forSale.tabs.map((t) => t.label),
          ['Klasik', 'Topping', 'Isi', 'Bomboloni', 'Saltbread']);
      expect(menu.forSale.singles[1].flavors, hasLength(10));
      expect(await StockRepository(db).soldOut('2026-12-19'), hasLength(1));
    });

    test('laporan sama dan draf lama bisa dibayar', () async {
      await create(3, v3Sql);
      final db = await migrate();
      final now = wib(19, 12);
      final users = {for (final u in await db.select(db.users).get()) u.name: u};
      final day = await ReportRepository(db, clock: () => now)
          .daily(actor: users['Katon']!, businessDate: '2026-12-18');
      expect((day.total, day.saleCount, day.voidedTotal), (190500, 2, 61000));
      expect(day.stock.map((s) => (s.name, s.level.available, s.difference)),
          [('Donat', 45, -2), ('Bomboloni', 15, 0)]);
      expect(day.products.map((p) => (p.name, p.qty, p.total)), [
        ('Donat Klasik', 1, 6000),
        ('Donat Topping', 3, 27500),
        ('Donat Isi', 2, 16000),
        ('Bomboloni Mini', 2, 10000),
        ('Saltbread', 1, 15000),
        ('Saltbread Manis', 1, 17000),
        ('Paket Mix Donat', 1, 40000),
        ('Paket Topping + Bomboloni Premium', 1, 59000),
      ]);

      final draft = (await SettingsRepository(db).cartDraft())!;
      expect((draft.total, draft.note), (2 * 9500 + 17000 + 26000, 'Kak Ayu'));
      final sales = SalesRepository(db, clock: () => now);
      // Menu lain baru punya stok, mulai dari 0.
      Future<String> pay() => sales.checkout(
          cashier: users['Sari']!,
          cart: draft,
          payment: const PaymentInput.qris());
      await expectLater(
          pay(), throwsApp('Stok Saltbread Manis Gula aren tinggal 0'));
      final flavorId = draft.lines[1].flavors.single.flavorId;
      await StockRepository(db, clock: () => now).addProduction(
          actor: users['Sari']!, changes: {menuId('stock', flavorId): 1});
      final id = await pay();
      final receipt = await sales.receiptOf(id, viewer: users['Sari']!);
      expect(receipt.items.map((i) => i.item.productName),
          ['Donat Topping', 'Saltbread Manis', 'Paket 3 Topping']);
      expect(receipt.items.expand((i) => i.flavors).map((f) => f.flavorName), [
        'Topping Oreo',
        'Saltbread Manis Gula aren',
        'Topping Matcha',
        'Topping Keju',
      ]);
      final stock = await StockRepository(db).levels('2026-12-19');
      expect(stock[donat]!.available, 12 - 2 - 5);
    });

    test('gagal di tengah tetap versi 3 utuh; mati setelah commit aman',
        () async {
      // Nama sementara yang dipakai langkah terakhir.
      final before =
          await create(3, v3Sql, changes: ['CREATE TABLE new_products (x)']);
      final failed = AppDatabase(NativeDatabase(file), clock: migrationTime);
      await expectLater(
          failed.customSelect('SELECT 1').get(), throwsA(anything));
      await failed.close();
      expect(versionOfFile(), 3);
      await withRaw(version: 3, (db) async {
        expect(await contents(db), before);
        expect(
            [
              for (final c in await select(db, 'PRAGMA table_info(flavors)'))
                c['name'],
            ],
            isNot(contains('price')));
        await db.customStatement('DROP TABLE new_products');
      });

      final killed = KilledDb(NativeDatabase(file));
      await expectLater(
          killed.customSelect('SELECT 1').get(), throwsA(anything));
      await killed.close();
      expect(versionOfFile(), 6);
      final db = await migrate();
      expect(await contents(db), before);
      await expectMigrated(db, stock: stockV3);
    });

    test('mati di antara langkah 3 dan 4: dilanjutkan dari versi 3', () async {
      final before = await createV1();
      final killed = KilledAfterDb(NativeDatabase(file), 3);
      await expectLater(
          killed.customSelect('SELECT 1').get(), throwsA(anything));
      await killed.close();
      expect(versionOfFile(), 3);
      final db = await migrate();
      expect(await contents(db), before);
      await expectMigrated(db);
    });
  });

  group('dari versi 4', () {
    final golden = jsonDecode(
            File('test/fixtures/kasir_v4_laporan.json').readAsStringSync())
        as Map<String, dynamic>;
    const stockV4 = [
      ('2026-12-16', 'Donat', 100, null),
      ('2026-12-16', 'Bomboloni', 40, null),
      ('2026-12-16', 'Donat', -3, null),
      ('2026-12-16', 'Donat', 0, 80),
      ('2026-12-16', 'Bomboloni', 0, 35),
      ('2026-12-17', 'Donat', 50, null),
      ('2026-12-17', 'Bomboloni', 20, null),
      ('2026-12-17', 'Donat', 0, 44),
      ('2026-12-17', 'Bomboloni', 0, 20),
      ('2026-12-17', 'Donat', 0, 42),
      ('2026-12-17', 'Bomboloni', 0, 17),
      ('2026-12-18', 'Donat', 30, null),
      ('2026-12-18', 'Bomboloni', 10, null),
      ('2026-12-19', 'Donat', 20, null),
      ('2026-12-19', 'Bomboloni', 8, null),
    ];
    final now = migrationTime();

    Future<Map<String, User>> usersOf(AppDatabase db) async =>
        {for (final u in await db.select(db.users).get()) u.name: u};

    /// Laporan sekarang dalam bentuk laporan versi 4: hanya kolom dan
    /// keterangan yang sudah ada waktu itu.
    Future<Map<String, Object?>> reportLikeV4(
        AppDatabase db, String from, String to) async {
      final r = await ReportRepository(db, clock: () => now).period(
          actor: (await usersOf(db))['Katon']!, period: ReportPeriod(from, to));
      final tables = Excel.decodeBytes(buildReportExcel(r)).tables;
      List<List<String?>> rows(String sheet) => [
            for (final row in tables[sheet]!.rows)
              [for (final c in row) c?.value?.toString()],
          ];
      final stock = rows('Stok');
      final columns = [
        for (final title in [
          'Tanggal', 'Stok', 'Produksi', 'Terjual', 'Sisa menurut aplikasi',
          'Sisa dihitung', 'Selisih',
        ])
          stock.first.indexOf(title),
      ];
      return {
        'flavors': [for (final f in r.flavors) '${f.name}: ${f.qty}'],
        for (final sheet in tables.keys)
          if (sheet == 'Stok')
            sheet: [
              ['Tanggal', 'Stok induk', ...stock.first.where((t) => const {
                    'Produksi', 'Terjual', 'Sisa menurut aplikasi',
                    'Sisa dihitung', 'Selisih',
                  }.contains(t))],
              for (final row in stock.skip(1)) [for (final i in columns) row[i]],
            ]
          else
            sheet: [
              for (final row in rows(sheet))
                if (!(row[1] ?? '').startsWith('Sebelum stok terbawa')) row,
            ],
      };
    }

    test('laporan semua tanggal lama identik, termasuk Excel', () async {
      final before = await create(4, v4Sql);
      final db = await migrate();
      expect(await contents(db), before);
      await expectMigrated(db, stock: stockV4);
      expect(golden, hasLength(5));
      for (final MapEntry(key: period, value: expected) in golden.entries) {
        final [from, to] = period.split('_');
        expect(await reportLikeV4(db, from, to), expected, reason: period);
      }

      // Sisa hari lama tidak terbawa, jadi sisa kemarin dan akhirnya kosong.
      final r = await ReportRepository(db, clock: () => now).period(
          actor: (await usersOf(db))['Katon']!,
          period: ReportPeriod('2026-12-18', '2026-12-19'));
      expect(r.hasOldStockDays, isTrue);
      expect(r.stock.map((s) => (s.name, s.opening, s.closing)), [
        ('Donat', null, null),
        ('Bomboloni', null, null),
        ('Donat', 0, 18),
        ('Bomboloni', 0, 7),
      ]);
    });

    test('stok awal = tersedia hari ini; tiap rasa menu lain punya stok 0',
        () async {
      await create(4, v4Sql);
      final db = await migrate();
      final levels = await StockRepository(db).levels('2026-12-19');
      expect(levels.values.map((l) => (l.name, l.available, l.onSale)), [
        ('Donat', 18, true),
        ('Bomboloni', 7, true),
        ('Saltbread Original', 0, true),
        ('Saltbread keju', 0, false),
        ('Saltbread Legit Gula aren', 0, true),
        ('Cheese Cake Nanas', 0, true),
      ]);
      final menu = await MenuRepository(db).load();
      for (final s in menu.singles) {
        for (final f in s.flavors) {
          expect(menu.catalog.stockItemOf[f.id],
              s.category.stockItemId ?? menuId('stock', f.id));
        }
      }
      expect({
        for (final i in await db.select(db.stockItems).get())
          i.name: i.carryFrom,
      }, {
        'Donat': '2026-12-19',
        'Bomboloni': '2026-12-19',
        'Saltbread Original': null,
        'Saltbread keju': null,
        'Saltbread Legit Gula aren': null,
        'Cheese Cake Nanas': null,
      });
    });

    test('shift lewat tengah malam: draf, void tanggal lama, dan hitungan',
        () async {
      await create(4, v4Sql);
      final db = await migrate();
      final users = await usersOf(db);
      final stock = StockRepository(db, clock: () => now);
      final sales = SalesRepository(db, clock: () => now);
      Future<int> donatLeft() async =>
          (await stock.levels('2026-12-19'))[donat]!.available;

      await sales.checkout(
          cashier: users['Sari']!,
          cart: (await SettingsRepository(db).cartDraft())!,
          payment: const PaymentInput.qris());
      expect(await donatLeft(), 13);

      // Penjualan tanggal 18 tidak pernah mengurangi stok sekarang.
      final old = await (db.select(db.sales)
            ..where((t) => t.businessDate.equals('2026-12-18')))
          .getSingle();
      await sales.voidSale(
          actor: users['Sari']!,
          saleId: old.id,
          ownerId: users['Katon']!.id,
          pin: '1234',
          reason: 'Salah input');
      expect(await donatLeft(), 13);

      final shifts = ShiftRepository(db, clock: () => now);
      final shift = (await shifts.watchOpenShift().first)!.shift;
      expect((await shifts.stockItemsToCount(shift.id)).map((i) => i.name),
          ['Donat', 'Bomboloni']);
      // Yang dihitung sisa sungguhan, termasuk sisa hari lama.
      await shifts.closeShift(
          actor: users['Sari']!,
          shiftId: shift.id,
          countedCash: 0,
          leftovers: {donat: 38, bomboloni: 14});
      expect(await donatLeft(), 38);
      final tomorrow = await StockRepository(db, clock: () => wib(20, 8))
          .levels('2026-12-20');
      expect(tomorrow[donat]!.carried, 38);
      for (final day in ['2026-12-16', '2026-12-17']) {
        expect(await reportLikeV4(db, day, day), golden['${day}_$day']);
      }
    });

    test('jam perangkat terlalu maju saat migrasi tidak menahan stok',
        () async {
      await create(4, v4Sql);
      final db = AppDatabase(NativeDatabase(file),
          clock: () => DateTime.utc(2030).millisecondsSinceEpoch);
      addTearDown(db.close);
      final users = await usersOf(db);
      final stock = StockRepository(db, clock: () => wib(20, 8));
      expect((await stock.levels('2026-12-20'))[donat]!.available, 0);
      await stock.addProduction(actor: users['Sari']!, changes: {donat: 5});
      expect((await stock.levels('2026-12-20'))[donat]!.available, 5);
      // Sebelum catatan mulai dihitung: ditolak, bukan hilang diam-diam.
      await expectLater(
          StockRepository(db, clock: () => wib(19, 8))
              .addProduction(actor: users['Sari']!, changes: {donat: 5}),
          throwsApp('Periksa jam'));
    });

    test('gagal di tengah tetap versi 4 utuh; mati setelah commit aman',
        () async {
      // Nama sementara yang dipakai langkah terakhir.
      final before =
          await create(4, v4Sql, changes: ['CREATE TABLE new_stock_days (x)']);
      final failed =
          AppDatabase(NativeDatabase(file), clock: migrationTime);
      await expectLater(
          failed.customSelect('SELECT 1').get(), throwsA(anything));
      await failed.close();
      expect(versionOfFile(), 4);
      await withRaw(version: 4, (db) async {
        expect(await contents(db), before);
        expect(await select(db, 'SELECT id FROM stock_items'), hasLength(2));
        await db.customStatement('DROP TABLE new_stock_days');
      });

      final killed = KilledDb(NativeDatabase(file));
      await expectLater(
          killed.customSelect('SELECT 1').get(), throwsA(anything));
      await killed.close();
      expect(versionOfFile(), 6);
      final db = await migrate();
      expect(await contents(db), before);
      await expectMigrated(db, stock: stockV4);
    });

    test('mati di antara langkah 4 dan 5: dilanjutkan dari versi 4', () async {
      final before = await createV1();
      final killed = KilledAfterDb(NativeDatabase(file), 4);
      await expectLater(
          killed.customSelect('SELECT 1').get(), throwsA(anything));
      await killed.close();
      expect(versionOfFile(), 4);
      final db = await migrate();
      expect(await contents(db), before);
      await expectMigrated(db);
    });
  });

  group('dari versi 5', () {
    /// Seluruh isi database, tanpa kolom bentuk yang baru.
    Future<Map<String, Object>> everything(GeneratedDatabase db) async => {
          for (final table in await select(
              db, "SELECT name FROM sqlite_master WHERE type = 'table'"))
            '${table['name']}': [
              for (final row in await select(
                  db, 'SELECT rowid AS r, * FROM ${table['name']} ORDER BY rowid'))
                {...row}..remove('shape'),
            ],
        };

    test('bentuk dari id bawaan, bukan nama; data lain tidak berubah',
        () async {
      await create(5, v5Sql);
      final before = await withRaw(everything, version: 5);
      expect(before['categories'], hasLength(5));
      expect(before['stock_days'], isNotEmpty);
      final db = await migrate();
      expect(await everything(db), before);
      expect(await select(db, 'PRAGMA foreign_key_check'), isEmpty);
      expect((await select(db, 'PRAGMA user_version')).single.values.single, 6);

      final menu = await MenuRepository(db).load();
      expect(menu.categories.map((c) => (c.category.name, c.shape)), [
        ('Donut', FlavorShape.donut),
        ('Bomboloni', FlavorShape.filled),
        ('Saltbread', FlavorShape.other),
        ('Cheese Cake', FlavorShape.other),
        // Menu lain yang kebetulan bernama Donat.
        ('Donat', FlavorShape.other),
      ]);
      final levels = await StockRepository(db).levels('2026-12-20');
      expect([
        for (final l in levels.values)
          if (l.available > 0) (l.name, l.available, l.shape, l.ring().total),
      ], [
        ('Donut', 51, FlavorShape.donut, 55),
        ('Bomboloni', 6, FlavorShape.filled, 6),
        ('Saltbread Original', 4, FlavorShape.other, 6),
        ('Donat Kentang', 5, FlavorShape.other, 5),
      ]);

      // Pesanan yang tersimpan sebelum pembaruan tetap bisa dibayar.
      await SalesRepository(db, clock: () => wib(20, 12)).checkout(
          cashier: (await db.select(db.users).get())
              .firstWhere((u) => u.name == 'Sari'),
          cart: (await SettingsRepository(db).cartDraft())!,
          payment: const PaymentInput.qris());
    });

    test('gagal di tengah tetap versi 5 utuh; mati setelah commit aman',
        () async {
      await create(5, v5Sql, changes: ['CREATE TABLE new_categories (x)']);
      final before = await withRaw(everything, version: 5);
      final failed = AppDatabase(NativeDatabase(file), clock: migrationTime);
      await expectLater(
          failed.customSelect('SELECT 1').get(), throwsA(anything));
      await failed.close();
      expect(versionOfFile(), 5);
      await withRaw(version: 5, (db) async {
        expect(await everything(db), before);
        await db.customStatement('DROP TABLE new_categories');
      });
      before.remove('new_categories');

      final killed = KilledDb(NativeDatabase(file));
      await expectLater(
          killed.customSelect('SELECT 1').get(), throwsA(anything));
      await killed.close();
      expect(versionOfFile(), 6);
      expect(await everything(await migrate()), before);
    });

    test('mati di antara langkah 5 dan 6: dilanjutkan dari versi 5', () async {
      final before = await create(4, v4Sql);
      final killed = KilledAfterDb(NativeDatabase(file), 5);
      await expectLater(
          killed.customSelect('SELECT 1').get(), throwsA(anything));
      await killed.close();
      expect(versionOfFile(), 5);
      final db = await migrate();
      expect(await contents(db), before);
      expect(versionOfFile(), 6);
    });
  });
}
