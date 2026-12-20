import 'package:drift/drift.dart';

import '../core/ids.dart';
import '../core/time.dart';
import '../domain/flavor_shape.dart';
import 'app_database.dart';

// "Donat Topping" dan seterusnya di bawah ini adalah kunci untuk menurunkan id
// tetap, bukan nama yang disimpan.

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

/// Warna gambar rasa awal; semua dari flavorPalette.
const seedFlavorColors = <String, int>{
  'Gula halus': 0xFFF7F2E8,
  'Susu vanila': 0xFFF3DDB3,
  'Susu coklat': 0xFFC68642,
  'Original': 0xFFF3DDB3,
  'Meses coklat': 0xFF4A2C1D,
  'Meses rainbow': 0xFFF29BB2,
  'Meses mint': 0xFF8FD3B6,
  'Lotus': 0xFFC68642,
  'Kacang': 0xFFE8843C,
  'Oreo': 0xFF2B2B2B,
  'Almond': 0xFFF3DDB3,
  'Keju': 0xFFF2B93B,
  'Chocomaltine': 0xFF7B4A2E,
  'Pistacio': 0xFF8DB255,
  'Vanila': 0xFFF8E08E,
  'Coklat': 0xFF7B4A2E,
  'Strawberry': 0xFFD64545,
  'Cream cheese': 0xFFF7F2E8,
  'Double choco': 0xFF4A2C1D,
  'Pistachio kunafa': 0xFF4F7F4B,
};

/// Kategori awal dalam urutan tampil beserta sub kategorinya. Masing-masing
/// punya stok induk bernama sama.
const seedCategories = <String, List<String>>{
  'Donat': ['Donat Klasik', 'Donat Topping'],
  'Bomboloni': ['Bomboloni Classic', 'Bomboloni Premium'],
};

/// Sub kategori awal dalam urutan tampil: kunci, nama, dan harga per pcs
/// (rupiah) semua rasanya.
const seedSingles = <(String, String, int)>[
  ('Donat Klasik', 'Klasik', 6000),
  ('Donat Topping', 'Topping', 9000),
  ('Bomboloni Classic', 'Classic', 10000),
  ('Bomboloni Premium', 'Premium', 12000),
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

  final categoryIds = <String, String>{};

  await db.transaction(() async {
    for (final (i, MapEntry(key: name, value: singles))
        in seedCategories.entries.indexed) {
      final categoryId = menuId('category', name);
      for (final single in singles) {
        categoryIds[single] = categoryId;
      }
      final stockId = menuId('stock', name);
      await db.into(db.stockItems).insert(StockItemsCompanion.insert(
            id: stockId,
            name: name,
            sortOrder: Value(i),
            createdAt: now,
            updatedAt: now,
          ));
      await db.into(db.categories).insert(CategoriesCompanion.insert(
            id: categoryId,
            name: name,
            stockItemId: Value(stockId),
            separateTabs: Value(name == 'Donat'),
            shape: Value(
                (name == 'Donat' ? FlavorShape.donut : FlavorShape.filled)
                    .name),
            sortOrder: Value(i),
            createdAt: now,
            updatedAt: now,
          ));
    }

    var order = 0;
    for (final (key, name, price) in seedSingles) {
      final id = menuId('single', key);
      singleIds[key] = id;
      await db.into(db.products).insert(ProductsCompanion.insert(
            id: id,
            kind: 'single',
            categoryId: Value(categoryIds[key]!),
            name: name,
            sortOrder: Value(order++),
            createdAt: now,
            updatedAt: now,
          ));
      var f = 0;
      for (final flavor in seedFlavors[key]!) {
        await db.into(db.flavors).insert(FlavorsCompanion.insert(
              // Jenisnya ikut, karena "Lotus" ada di dua jenis.
              id: menuId('flavor', '$key/$flavor'),
              productId: id,
              name: flavor,
              price: price,
              color: seedFlavorColors[flavor]!,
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
            price: Value(price),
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
