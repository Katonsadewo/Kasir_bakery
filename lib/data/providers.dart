import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase(openAppConnection());
  ref.onDispose(db.close);
  return db;
});

/// Satu jenis satuan beserta rasanya.
class SingleWithFlavors {
  SingleWithFlavors(this.product, this.flavors);
  final Product product;
  final List<Flavor> flavors;
}

/// Satu paket beserta isinya (nama jenis dan jumlah).
class BundleWithItems {
  BundleWithItems(this.product, this.items);
  final Product product;
  final List<({String name, int qty})> items;
}

class MenuData {
  MenuData(this.singles, this.bundles);
  final List<SingleWithFlavors> singles;
  final List<BundleWithItems> bundles;
}

final menuProvider = FutureProvider<MenuData>((ref) async {
  final db = ref.watch(databaseProvider);
  final products = await (db.select(db.products)
        ..where((t) => t.isActive.equals(true))
        ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
      .get();
  final flavors = await (db.select(db.flavors)
        ..where((t) => t.isActive.equals(true))
        ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
      .get();
  final items = await db.select(db.bundleItems).get();
  final byId = {for (final p in products) p.id: p};

  final singles = [
    for (final p in products.where((p) => p.kind == 'single'))
      SingleWithFlavors(p, flavors.where((f) => f.productId == p.id).toList()),
  ];
  final bundles = [
    for (final p in products.where((p) => p.kind == 'bundle'))
      BundleWithItems(p, [
        for (final i in items.where((i) => i.bundleId == p.id))
          (name: byId[i.productId]!.name, qty: i.qty),
      ]),
  ];
  return MenuData(singles, bundles);
});
