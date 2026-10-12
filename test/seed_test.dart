import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/core/time.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/seed.dart';

void main() {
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
    expect(price['Donat Klasik'], 6000);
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

  test('format rupiah dan tanggal bisnis WIB', () {
    expect(formatRupiah(16000).replaceAll(' ', ' '), 'Rp 16.000');
    // 2026-10-12 18:00 UTC = 2026-10-13 01:00 WIB
    final ms = DateTime.utc(2026, 10, 12, 18).millisecondsSinceEpoch;
    expect(businessDateOf(ms), '2026-10-13');
  });
}
