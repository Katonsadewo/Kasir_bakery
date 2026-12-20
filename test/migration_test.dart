import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/ids.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/migrations.dart';
import 'package:kasir_donat/data/repositories/auth_repository.dart';
import 'package:kasir_donat/data/repositories/menu_repository.dart';
import 'package:kasir_donat/data/repositories/report_repository.dart';
import 'package:kasir_donat/data/repositories/sales_repository.dart';
import 'package:kasir_donat/data/repositories/settings_repository.dart';
import 'package:kasir_donat/data/repositories/stock_repository.dart';
import 'package:kasir_donat/data/seed.dart';
import 'package:kasir_donat/domain/cart.dart';
import 'package:kasir_donat/domain/menu.dart';

import 'helpers.dart';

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
  KilledDb(super.e);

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
  KilledAfterDb(super.e, this.last);

  final int last;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onUpgrade: (m, from, to) async {
          if (from < 2 && last >= 2) await migrateToV2(this);
          if (from < 3 && last >= 3) await migrateToV3(this);
          throw StateError('mati');
        },
      );
}

void main() {
  late Directory dir;
  late File file;
  final v1Sql = File('test/fixtures/kasir_v1.sql').readAsStringSync();
  final v2Sql = File('test/fixtures/kasir_v2.sql').readAsStringSync();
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
    final db = AppDatabase(NativeDatabase(file));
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
    expect((await select(db, 'PRAGMA user_version')).single.values.single, 4);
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

  for (final (version, sql) in [(1, v1Sql), (2, v2Sql), (3, v3Sql)]) {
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
      const items = 'SELECT id, name, is_active, sort_order FROM stock_items '
          'ORDER BY sort_order';
      expect(await select(migrated, items), await select(fresh, items));
      for (final sql in [
        'SELECT id, name, stock_item_id, separate_tabs, is_active, sort_order '
            'FROM categories ORDER BY rowid',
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
    final failed = AppDatabase(NativeDatabase(file));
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
    expect(versionOfFile(), 4);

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
      'SELECT rowid AS r, * FROM stock_days ORDER BY rowid',
      'SELECT rowid AS r, * FROM flavor_marks ORDER BY rowid',
      'SELECT rowid AS r, * FROM stock_items ORDER BY rowid',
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
      final failed = AppDatabase(NativeDatabase(file));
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
      expect(versionOfFile(), 4);
      final db = await migrate();
      expect(await contents(db), before);
      await expectMigrated(db, stock: stockV2);
    });
  });

  group('dari versi 3', () {
    const tables = [
      'stock_days',
      'stock_items',
      'flavor_marks',
      'categories',
      'sale_item_flavors',
    ];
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
          for (final table in tables)
            await select(db, 'SELECT rowid AS r, * FROM $table ORDER BY rowid'),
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
      final id = await sales.checkout(
          cashier: users['Sari']!,
          cart: draft,
          payment: const PaymentInput.qris());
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
      final failed = AppDatabase(NativeDatabase(file));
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
      expect(versionOfFile(), 4);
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
}
