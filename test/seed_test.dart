import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/core/time.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/repositories/settings_repository.dart';
import 'package:kasir_donat/data/seed.dart';
import 'package:kasir_donat/domain/menu.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late AppDatabase db;

  setUp(() => db = AppDatabase(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('seed membuat 4 jenis satuan, 12 paket, dan semua rasa', () async {
    final products = await db.select(db.products).get();
    expect(products.where((p) => p.kind == 'single'), hasLength(4));
    expect(products.where((p) => p.kind == 'bundle'), hasLength(12));

    final flavors = await db.select(db.flavors).get();
    final expected = seedFlavors.values.fold<int>(0, (a, b) => a + b.length);
    expect(flavors, hasLength(expected)); // 4 + 10 + 3 + 4 = 21
  });

  test('harga paket sesuai daftar owner', () async {
    final products = await db.select(db.products).get();
    final price = {for (final p in products) p.name: p.price};
    expect(price['Paket Mix Bomboloni'], 62000);
    expect(price['Paket Mix Donat'], 40000);
    expect(products.where((p) => p.kind == 'single').map((p) => p.price),
        everyElement(isNull));
    expect({
      for (final f in await db.select(db.flavors).get())
        (products.firstWhere((p) => p.id == f.productId).name, f.price),
    }, {
      ('Klasik', 6000),
      ('Topping', 9000),
      ('Classic', 10000),
      ('Premium', 12000),
    });
  });

  test('kategori punya stok induk, jenis satuan punya kategori', () async {
    final stock = {
      for (final i in await db.select(db.stockItems).get()) i.id: i.name,
    };
    final categories = await db.select(db.categories).get();
    expect(
        categories.map((c) => (c.name, stock[c.stockItemId], c.separateTabs)), [
      ('Donat', 'Donat', true),
      ('Bomboloni', 'Bomboloni', false),
    ]);
    final names = {for (final c in categories) c.id: c.name};
    final products = await db.select(db.products).get();
    expect({
      for (final p in products)
        if (p.kind == 'single') p.name: names[p.categoryId],
    }, {
      'Klasik': 'Donat',
      'Topping': 'Donat',
      'Classic': 'Bomboloni',
      'Premium': 'Bomboloni',
    });
    expect(products.where((p) => p.kind == 'bundle').map((p) => p.categoryId),
        everyElement(isNull));

    // Dijaga database juga.
    final single = db.update(db.products)..where((t) => t.kind.equals('single'));
    await expectLater(
        single.write(const ProductsCompanion(categoryId: Value(null))),
        throwsA(anything));
    await expectLater(single.write(const ProductsCompanion(price: Value(1))),
        throwsA(anything));
    final bundle = db.update(db.products)..where((t) => t.kind.equals('bundle'));
    await expectLater(bundle.write(const ProductsCompanion(price: Value(null))),
        throwsA(anything));
  });

  test('warna rasa awal ada di palet', () async {
    final palette = {for (final c in flavorPalette) c.argb};
    expect(palette, hasLength(flavorPalette.length));
    expect(palette, contains(defaultFlavorColor));
    for (final f in await db.select(db.flavors).get()) {
      expect(palette, contains(f.color), reason: f.name);
    }
  });

  test('isi paket Mix Donat = 3 Klasik + 3 Topping', () async {
    final products = await db.select(db.products).get();
    final mix = products.firstWhere((p) => p.name == 'Paket Mix Donat');
    final items = await (db.select(db.bundleItems)
          ..where((t) => t.bundleId.equals(mix.id)))
        .get();
    expect(items.map((i) => i.qty), [3, 3]);
  });

  test('device_id dan device_role tersimpan', () async {
    final s = await db.select(db.appSettings).get();
    expect(s.map((e) => e.key), containsAll(['device_id', 'device_role']));
  });

  test('id menu sama di semua perangkat, device_id berbeda', () async {
    final other = AppDatabase(NativeDatabase.memory());
    addTearDown(other.close);

    Future<List<String>> menuIds(AppDatabase db) async => [
          for (final i in await db.select(db.stockItems).get()) i.id,
          for (final c in await db.select(db.categories).get()) c.id,
          for (final p in await db.select(db.products).get()) p.id,
          for (final f in await db.select(db.flavors).get()) f.id,
        ];
    Future<Set<(String, String, int)>> contents(AppDatabase db) async => {
          for (final i in await db.select(db.bundleItems).get())
            (i.bundleId, i.productId, i.qty),
        };
    final ids = await menuIds(db);
    expect(ids, hasLength(2 + 2 + 4 + 12 + 21));
    expect(ids.toSet(), hasLength(ids.length));
    expect(await menuIds(other), ids);
    expect(await contents(other), await contents(db));
    expect(await SettingsRepository(other).deviceId(),
        isNot(await SettingsRepository(db).deviceId()));
  });

  // Bila tes ini gagal, perangkat baru tidak lagi cocok dengan yang lama.
  test('id menu terkunci', () async {
    final products = {
      for (final p in await db.select(db.products).get()) p.name: p.id,
    };
    final lotus = {
      for (final f in await db.select(db.flavors).get())
        if (f.name == 'Lotus') f.productId: f.id,
    };
    final stock = {
      for (final i in await db.select(db.stockItems).get()) i.name: i.id,
    };
    expect(stock, {
      'Donat': '5fbf3f7d-0f4c-5ef5-a0a8-5d4df5fa628f',
      'Bomboloni': 'c00e0ee6-a049-5fd1-960c-9491206a0f64',
    });
    expect(products['Topping'], '2ece91dc-01d2-5d89-ab9d-5a1ce0b5bac3');
    expect(products['Paket Mix Bomboloni'], 'eaa71d0c-1920-57bd-9601-517536d2e8a2');
    expect(lotus, {
      products['Topping']: '943ec479-5ec0-54fe-98b3-d50f8054fa52',
      products['Premium']: '59db2c5f-194d-5d37-8ee7-bcfff25e41d2',
    });
  });

  test('format rupiah dan tanggal bisnis WIB', () {
    expect(formatRupiah(16000).replaceAll(' ', ' '), 'Rp 16.000');
    // 2026-10-12 18:00 UTC = 2026-10-13 01:00 WIB
    final ms = DateTime.utc(2026, 10, 12, 18).millisecondsSinceEpoch;
    expect(businessDateOf(ms), '2026-10-13');
  });
}
