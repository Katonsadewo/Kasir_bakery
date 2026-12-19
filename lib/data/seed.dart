import 'package:drift/drift.dart';

import '../core/ids.dart';
import '../core/time.dart';
import 'app_database.dart';

/// Rasa awal per jenis satuan (sumber: owner).
const seedFlavors = <String, List<String>>{
  'Donat Klasik': ['Gula halus', 'Susu vanila', 'Susu coklat', 'Original'],
  'Donat Topping': [
    'Meses coklat', 'Meses rainbow', 'Meses mint', 'Lotus', 'Kacang',
    'Oreo', 'Almond', 'Keju', 'Chocomaltine', 'Pistacio',
  ],
  'Bomboloni Classic': ['Vanila', 'Coklat', 'Strawberry'],
  'Bomboloni Premium': ['Cream cheese', 'Double choco', 'Lotus', 'Pistachio kunafa'],
};

/// Stok induk dalam urutan tampil, dan jenis satuan yang memakainya.
const seedStockItems = <String, List<String>>{
  'Donat': ['Donat Klasik', 'Donat Topping'],
  'Bomboloni': ['Bomboloni Classic', 'Bomboloni Premium'],
};

/// Harga satuan (rupiah) dalam urutan tampil.
const seedSingles = <(String, int)>[
  ('Donat Klasik', 6000),
  ('Donat Topping', 9000),
  ('Bomboloni Classic', 10000),
  ('Bomboloni Premium', 12000),
];

/// Paket harga tetap: nama, harga, isi (nama jenis, qty).
const seedBundles = <(String, int, List<(String, int)>)>[
  ('Paket 3 Klasik', 16000, [('Donat Klasik', 3)]),
  ('Paket 3 Topping', 25000, [('Donat Topping', 3)]),
  ('Paket 6 Klasik', 32000, [('Donat Klasik', 6)]),
  ('Paket 6 Topping', 50000, [('Donat Topping', 6)]),
  ('Paket Mix Donat', 40000, [('Donat Klasik', 3), ('Donat Topping', 3)]),
  ('Paket 3 Bomboloni Classic', 28000, [('Bomboloni Classic', 3)]),
  ('Paket 3 Bomboloni Premium', 34000, [('Bomboloni Premium', 3)]),
  ('Paket Mix Bomboloni', 62000, [('Bomboloni Classic', 3), ('Bomboloni Premium', 3)]),
  ('Paket Klasik + Bomboloni Classic', 44000, [('Donat Klasik', 3), ('Bomboloni Classic', 3)]),
  ('Paket Klasik + Bomboloni Premium', 50000, [('Donat Klasik', 3), ('Bomboloni Premium', 3)]),
  ('Paket Topping + Bomboloni Classic', 53000, [('Donat Topping', 3), ('Bomboloni Classic', 3)]),
  ('Paket Topping + Bomboloni Premium', 59000, [('Donat Topping', 3), ('Bomboloni Premium', 3)]),
];

/// Mengisi menu awal. Dipanggil sekali saat database pertama dibuat. Id menu
/// tetap (lihat [menuId]), sedangkan device_id acak per perangkat.
Future<void> seedInitialData(AppDatabase db) async {
  final now = nowMs();
  final singleIds = <String, String>{};

  final stockIds = <String, String>{};

  await db.transaction(() async {
    for (final (i, MapEntry(key: name, value: singles))
        in seedStockItems.entries.indexed) {
      final id = menuId('stock', name);
      for (final single in singles) {
        stockIds[single] = id;
      }
      await db.into(db.stockItems).insert(StockItemsCompanion.insert(
            id: id,
            name: name,
            sortOrder: Value(i),
            createdAt: now,
            updatedAt: now,
          ));
    }

    var order = 0;
    for (final (name, price) in seedSingles) {
      final id = menuId('single', name);
      singleIds[name] = id;
      await db.into(db.products).insert(ProductsCompanion.insert(
            id: id,
            kind: 'single',
            stockItemId: Value(stockIds[name]!),
            name: name,
            price: price,
            sortOrder: Value(order++),
            createdAt: now,
            updatedAt: now,
          ));
      var f = 0;
      for (final flavor in seedFlavors[name]!) {
        await db.into(db.flavors).insert(FlavorsCompanion.insert(
              // Jenisnya ikut, karena "Lotus" ada di dua jenis.
              id: menuId('flavor', '$name/$flavor'),
              productId: id,
              name: flavor,
              sortOrder: Value(f++),
              createdAt: now,
              updatedAt: now,
            ));
      }
    }

    for (final (name, price, items) in seedBundles) {
      final id = menuId('bundle', name);
      await db.into(db.products).insert(ProductsCompanion.insert(
            id: id,
            kind: 'bundle',
            name: name,
            price: price,
            sortOrder: Value(order++),
            createdAt: now,
            updatedAt: now,
          ));
      for (final (single, qty) in items) {
        await db.into(db.bundleItems).insert(BundleItemsCompanion.insert(
              bundleId: id,
              productId: singleIds[single]!,
              qty: qty,
            ));
      }
    }

    await db.into(db.appSettings).insert(
          AppSettingsCompanion.insert(key: 'device_id', value: newId()),
        );
    await db.into(db.appSettings).insert(
          AppSettingsCompanion.insert(key: 'device_role', value: 'cashier'),
        );
  });
}
