import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/app_exception.dart';
import '../../core/ids.dart';
import '../../core/time.dart';
import '../../domain/availability.dart';
import '../../domain/cart.dart';
import '../../domain/flavor_shape.dart';
import '../../domain/menu.dart';
import '../app_database.dart';
import 'auth_repository.dart';

/// Satu sub kategori beserta rasanya.
class SingleWithFlavors {
  const SingleWithFlavors(this.product, this.flavors, {required this.category});

  final Product product;
  final List<Flavor> flavors;
  final Category category;

  /// Bentuk gambar semua rasanya.
  FlavorShape get shape => FlavorShape.parse(category.shape);

  /// Nama pendek untuk tampilan, misal "Topping".
  String get name => product.name;

  /// Nama di struk dan laporan, misal "Donat Topping".
  String get fullName =>
      subcategoryFullName(category: category.name, subcategory: product.name);

  /// Misal "Topping Oreo". [flavor] boleh nama yang sedang diketik.
  String labelOfName(String flavor) => flavorLabel(
        category: category.name,
        separateTabs: category.separateTabs,
        subcategory: product.name,
        flavor: flavor,
      );
  String labelOf(Flavor flavor) => labelOfName(flavor.name);

  /// Harga rasa aktif yang termurah dan termahal; null bila tidak ada.
  SinglesTotal? get activePrices {
    final prices = [for (final f in flavors) if (f.isActive) f.price]..sort();
    return prices.isEmpty ? null : (min: prices.first, max: prices.last);
  }

  /// Tampil di kasir: sub kategori dan kategorinya aktif, dan ada rasa aktif.
  bool get onSale =>
      category.isActive && product.isActive && flavors.any((f) => f.isActive);
}

/// Satu kategori beserta semua sub kategorinya.
class CategoryMenu {
  const CategoryMenu(this.category, this.singles);

  final Category category;
  final List<SingleWithFlavors> singles;

  FlavorShape get shape => FlavorShape.parse(category.shape);

  /// Menu lain yang hanya punya satu sub kategori bernama sama; ganti nama
  /// salah satunya mengubah keduanya.
  bool get isPaired =>
      singles.length == 1 &&
      nameKey(singles.single.name) == nameKey(category.name);
}

/// Satu paket beserta isinya (jenis, jumlah, dan rasa aktifnya).
class BundleWithItems {
  const BundleWithItems(this.product, this.items,
      {required this.onSale, required this.singles});

  final Product product;
  final List<BundleItemInfo> items;

  /// Tampil di kasir: paketnya aktif dan semua isinya dijual.
  final bool onSale;

  /// Total harga isinya bila dibeli satuan sekarang; lihat
  /// [BundlePriceCheck.singles].
  final SinglesTotal? singles;

  /// Harga paket yang tersimpan.
  int get price => product.price!;

  /// Isi paket untuk BundleSelection.
  Map<String, int> get needs => {for (final i in items) i.productId: i.qty};

  /// Dibanding beli satuan. [price] = harga yang sedang diketik; tanpa itu
  /// memakai harga tersimpan.
  BundlePriceCheck priceCheck([int? price]) => BundlePriceCheck(
      price: price ?? this.price, singles: singles);

  /// Pilihan awal saat baris keranjang [line] disunting, atau kosong. Rasa yang
  /// berhenti dijual atau pindah sub kategori dibuang supaya bisa diganti.
  BundleSelection selectionFrom(CartLine? line) => BundleSelection(
        needs: needs,
        flavors: [
          for (final f in line?.flavors ?? const <CartFlavor>[])
            if (items.any((i) =>
                i.productId == f.productId &&
                i.flavorIds.contains(f.flavorId)))
              f,
        ],
      );
}

/// Satu tab satuan di layar kasir.
class MenuTab {
  const MenuTab({
    required this.id,
    required this.label,
    required this.singles,
    required this.showTitles,
  });

  /// Id kategori atau sub kategori; tetap walau tab lain bertambah.
  final String id;
  final String label;
  final List<SingleWithFlavors> singles;

  /// Tampilkan [SingleWithFlavors.name] di atas tiap kelompok rasa.
  final bool showTitles;
}

/// Yang bisa dijual sekarang, hanya berisi rasa aktif.
class MenuData {
  const MenuData(this.singles, this.bundles, {required this.tabs});

  final List<SingleWithFlavors> singles;
  final List<BundleWithItems> bundles;

  /// Tab satuan dalam urutan tampil; tab Paket tidak termasuk.
  final List<MenuTab> tabs;
}

/// Menu lengkap, termasuk yang berhenti dijual.
class FullMenu {
  const FullMenu({
    required this.categories,
    required this.bundles,
    required this.forSale,
    required this.catalog,
  });

  final List<CategoryMenu> categories;
  final List<BundleWithItems> bundles;
  final MenuData forSale;
  final MenuCatalog catalog;

  Iterable<SingleWithFlavors> get singles =>
      categories.expand((c) => c.singles);

  /// Akibat memindahkan rasa, untuk diberitahukan di form. Null bila rasa atau
  /// sub kategorinya tidak ada, atau tidak pindah. [levels] = stok sekarang.
  FlavorMove? moveOf({
    required String flavorId,
    required String toId,
    required Map<String, StockLevel> levels,
  }) {
    final from = singles
        .where((s) => s.flavors.any((f) => f.id == flavorId))
        .firstOrNull;
    final to = singles.where((s) => s.product.id == toId).firstOrNull;
    if (from == null || to == null || from.product.id == toId) return null;
    final flavor = from.flavors.firstWhere((f) => f.id == flavorId);
    final isLast = from.onSale &&
        from.flavors.every((f) => f.isActive == (f.id == flavorId));
    return FlavorMove(
      from: from,
      to: to,
      ownStock: levels[flavor.stockItemId]?.available ?? 0,
      hiddenBundles: [
        if (isLast)
          for (final b in bundles)
            if (b.onSale && b.needs.containsKey(from.product.id))
              b.product.name,
      ],
    );
  }
}

/// Akibat memindahkan satu rasa ke sub kategori lain.
class FlavorMove {
  const FlavorMove({
    required this.from,
    required this.to,
    required this.ownStock,
    required this.hiddenBundles,
  });

  final SingleWithFlavors from;
  final SingleWithFlavors to;

  /// Sisa di stok milik rasa ini sendiri; 0 bila belum pernah punya.
  final int ownStock;

  /// Nama paket yang tidak tampil lagi di kasir, karena ini rasa aktif terakhir
  /// di sub kategori asalnya.
  final List<String> hiddenBundles;

  /// Pindah antar menu lain tidak mengganti stok: rasa membawa stoknya sendiri.
  bool get changesStock => from.category.stockItemId != to.category.stockItemId;

  /// Siap tampil; null bila stoknya tetap. Stok induk selalu bernama sama
  /// dengan kategorinya.
  String? get stockNote {
    if (!changesStock) return null;
    if (to.category.stockItemId == null) {
      return 'Setelah dipindah, rasa ini memakai stoknya sendiri, sekarang '
          '$ownStock pcs. Penjualan lama tetap di stok ${from.category.name}.';
    }
    final now = 'Setelah dipindah, rasa ini memakai stok ${to.category.name}.';
    if (from.category.stockItemId != null) {
      return '$now Penjualan lama tetap di stok ${from.category.name}.';
    }
    return ownStock == 0
        ? now
        : '$now Sisa $ownStock pcs di stok lamanya tidak ikut pindah dan tetap '
            'tampil di layar Stok sampai dibuang atau dihitung habis.';
  }
}

/// Menu dan harga. Semua boleh melihat, hanya owner yang boleh mengubah. Tidak
/// ada hapus: yang tidak dipakai lagi berhenti dijual.
class MenuRepository {
  MenuRepository(this._db, {int Function() clock = nowMs})
      : _now = clock,
        _auth = AuthRepository(_db, clock: clock);

  final AppDatabase _db;
  final int Function() _now;
  final AuthRepository _auth;

  Stream<FullMenu> watch() =>
      // Hanya pemicu; lihat ReportRepository.watchDaily.
      _db
          .customSelect('SELECT 1 AS menu', readsFrom: {
            _db.categories,
            _db.products,
            _db.flavors,
            _db.bundleItems,
          })
          .watch()
          .asyncMap((_) => load());

  Future<FullMenu> load() => _db.transaction(() async {
        final categories = await (_db.select(_db.categories)
              ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
            .get();
        final products = await (_db.select(_db.products)
              ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
            .get();
        final flavors = await (_db.select(_db.flavors)
              ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
            .get();
        return _build(
            categories, products, flavors, await _db.select(_db.bundleItems).get());
      });

  FullMenu _build(List<Category> categories, List<Product> products,
      List<Flavor> flavors, List<BundleItem> bundleItems) {
    final menus = [
      for (final category in categories)
        CategoryMenu(category, [
          for (final p in products)
            if (p.categoryId == category.id)
              SingleWithFlavors(
                  p, [for (final f in flavors) if (f.productId == p.id) f],
                  category: category),
        ]),
    ];
    final singles = [for (final m in menus) ...m.singles];
    final singleOf = {for (final s in singles) s.product.id: s};

    final bundles = <BundleWithItems>[];
    for (final p in products.where((p) => p.kind == 'bundle')) {
      final contents = [
        for (final i in bundleItems)
          if (i.bundleId == p.id) (single: singleOf[i.productId]!, qty: i.qty),
      ];
      bundles.add(BundleWithItems(
        p,
        [
          for (final (:single, :qty) in contents)
            (
              productId: single.product.id,
              name: single.fullName,
              qty: qty,
              flavorIds: [
                for (final f in single.flavors)
                  if (f.isActive) f.id,
              ],
            ),
        ],
        onSale: p.isActive && contents.every((c) => c.single.onSale),
        singles: _totalOf(contents),
      ));
    }

    final saleMenus = [
      for (final m in menus)
        CategoryMenu(m.category, [
          for (final s in m.singles)
            if (s.onSale)
              SingleWithFlavors(
                  s.product, s.flavors.where((f) => f.isActive).toList(),
                  category: s.category),
        ]),
    ];

    return FullMenu(
      categories: menus,
      bundles: bundles,
      forSale: MenuData(
        [for (final m in saleMenus) ...m.singles],
        bundles.where((b) => b.onSale).toList(),
        tabs: [for (final m in saleMenus) ..._tabsOf(m)],
      ),
      catalog: MenuCatalog(
        products: {
          for (final s in singles)
            s.product.id: CatalogProduct(
              id: s.product.id,
              name: s.fullName,
              isBundle: false,
              onSale: s.category.isActive && s.product.isActive,
            ),
          for (final b in bundles)
            b.product.id: CatalogProduct(
              id: b.product.id,
              name: b.product.name,
              price: b.price,
              isBundle: true,
              onSale: b.onSale,
              needs: b.needs,
            ),
        },
        flavors: {
          for (final s in singles)
            for (final f in s.flavors)
              f.id: CatalogFlavor(
                id: f.id,
                productId: f.productId,
                label: s.labelOf(f),
                price: f.price,
                onSale:
                    s.category.isActive && s.product.isActive && f.isActive,
              ),
        },
        stockItemOf: {
          for (final s in singles)
            for (final f in s.flavors)
              // Repository menjamin salah satunya terisi.
              if (s.category.stockItemId ?? f.stockItemId case final id?)
                f.id: id,
        },
      ),
    );
  }

  /// Null bila salah satu isinya tanpa rasa aktif.
  SinglesTotal? _totalOf(
      List<({SingleWithFlavors single, int qty})> contents) {
    var (min, max) = (0, 0);
    for (final (:single, :qty) in contents) {
      final prices = single.activePrices;
      if (prices == null) return null;
      min += prices.min * qty;
      max += prices.max * qty;
    }
    return (min: min, max: max);
  }

  Iterable<MenuTab> _tabsOf(CategoryMenu menu) sync* {
    final CategoryMenu(:category, :singles) = menu;
    if (category.separateTabs) {
      for (final s in singles) {
        yield MenuTab(
            id: s.product.id, label: s.name, singles: [s], showTitles: false);
      }
    } else if (singles.isNotEmpty) {
      yield MenuTab(
        id: category.id,
        label: category.name,
        singles: singles,
        showTitles:
            singles.any((s) => nameKey(s.name) != nameKey(category.name)),
      );
    }
  }

  /// Menambah menu lain beserta satu sub kategori bernama sama, yang
  /// dikembalikan. Baru tampil di kasir setelah punya rasa; tiap rasanya punya
  /// stok sendiri.
  Future<Product> addCategory({
    required User actor,
    required String name,
    FlavorShape shape = FlavorShape.other,
  }) {
    return _asOwner(actor, (menu) async {
      final clean = checkName(name);
      final now = _now();
      final id = newId();
      await _db.into(_db.categories).insert(CategoriesCompanion.insert(
            id: id,
            name: clean,
            shape: Value(shape.name),
            sortOrder: Value(
                _next(menu.categories.map((c) => c.category.sortOrder))),
            createdAt: now,
            updatedAt: now,
          ));
      final product = await _insertSubcategory(menu, id, clean);
      await _checkNames({id, product.id});
      await _audit(actor, 'add_category', 'categories', id, clean,
          after: {'name': clean, 'shape': shape.name});
      await _auditSubcategory(actor, product, clean);
      return product;
    });
  }

  /// Menambah sub kategori. Harganya diisi saat menambah rasa.
  Future<Product> addSubcategory({
    required User actor,
    required String categoryId,
    required String name,
  }) {
    return _asOwner(actor, (menu) async {
      final category = _categoryOf(menu, categoryId).category;
      final clean = checkName(name);
      final product = await _insertSubcategory(menu, categoryId, clean);
      await _checkNames({product.id});
      await _auditSubcategory(
          actor,
          product,
          subcategoryFullName(category: category.name, subcategory: clean));
      return product;
    });
  }

  /// Nama dan bentuk gambar, disimpan bersama atau tidak sama sekali. Nama yang
  /// tidak berubah tidak diperiksa. Transaksi lama tetap memakai nama saat
  /// dijual. Stok induk kategori ini ikut berganti nama; nama paket tidak.
  /// Lihat [CategoryMenu.isPaired].
  Future<void> updateCategory({
    required User actor,
    required String categoryId,
    required String name,
    required FlavorShape shape,
  }) {
    return _asOwner(actor, (menu) async {
      final category = _categoryOf(menu, categoryId);
      if (name != category.category.name) {
        await _renameCategory(actor, category, name);
      }
      if (shape != category.shape) {
        await (_db.update(_db.categories)
              ..where((t) => t.id.equals(categoryId)))
            .write(CategoriesCompanion(
                shape: Value(shape.name), updatedAt: Value(_now())));
        await _audit(
            actor, 'change_shape', 'categories', categoryId, cleanName(name),
            before: {'shape': category.category.shape},
            after: {'shape': shape.name});
      }
    });
  }

  Future<void> _renameCategory(
          User actor, CategoryMenu category, String name) =>
      _rename(actor, checkName(name),
          category: category,
          single: category.isPaired ? category.singles.single : null);

  /// Seperti ganti nama di [updateCategory], untuk satu sub kategori.
  Future<void> renameSubcategory({
    required User actor,
    required String subcategoryId,
    required String name,
  }) {
    return _asOwner(actor, (menu) async {
      final single = _singleOf(menu, subcategoryId);
      final category = _categoryOf(menu, single.category.id);
      await _rename(actor, checkName(name),
          category: category.isPaired ? category : null, single: single);
    });
  }

  /// Menu lain: stok rasa ini dibuat sekalian, mulai dari 0.
  Future<Flavor> addFlavor({
    required User actor,
    required String subcategoryId,
    required String name,
    required int price,
    required int color,
  }) {
    return _asOwner(actor, (menu) async {
      final single = _singleOf(menu, subcategoryId);
      final clean = checkName(name);
      checkPrice(price);
      _checkColor(color);

      final now = _now();
      final flavor =
          await _db.into(_db.flavors).insertReturning(FlavorsCompanion.insert(
                id: newId(),
                productId: subcategoryId,
                name: clean,
                price: price,
                color: color,
                sortOrder: Value(_next(single.flavors.map((f) => f.sortOrder))),
                createdAt: now,
                updatedAt: now,
              ));
      await _checkNames({flavor.id});
      await _syncFlavorStocks();
      await _audit(
          actor, 'add_flavor', 'flavors', flavor.id, single.labelOf(flavor),
          after: _flavorDetail(single, flavor));
      return (_db.select(_db.flavors)..where((t) => t.id.equals(flavor.id)))
          .getSingle();
    });
  }

  /// Mengubah rasa, termasuk memindahkannya ke sub kategori lain: id dan tanda
  /// habisnya tetap, urutannya di akhir. Transaksi lama tetap memakai nama,
  /// harga, dan stok induk saat dijual. Lihat [FullMenu.moveOf].
  Future<void> updateFlavor({
    required User actor,
    required String flavorId,
    required String subcategoryId,
    required String name,
    required int price,
    required int color,
  }) {
    return _asOwner(actor, (menu) async {
      final (from, flavor) = _flavorOf(menu, flavorId);
      final to = _singleOf(menu, subcategoryId);
      final clean = checkName(name);
      checkPrice(price);
      _checkColor(color);

      final moved = flavor.productId != subcategoryId;
      final changed = flavor.copyWith(
        productId: subcategoryId,
        name: clean,
        price: price,
        color: color,
        sortOrder: moved ? _next(to.flavors.map((f) => f.sortOrder)) : null,
      );
      if (changed == flavor) return;
      await _db
          .update(_db.flavors)
          .replace(changed.copyWith(updatedAt: _now()));
      await _checkNames({flavorId});
      await _syncFlavorStocks();
      await _audit(
          actor, 'update_flavor', 'flavors', flavorId, to.labelOf(changed),
          before: _flavorDetail(from, flavor),
          after: _flavorDetail(to, changed));
    });
  }

  /// Satu harga untuk semua rasa di sebuah sub kategori, termasuk yang berhenti
  /// dijual. Harga paket tidak ikut berubah. Mengembalikan jumlah rasa yang
  /// harganya berubah.
  Future<int> setAllFlavorPrices({
    required User actor,
    required String subcategoryId,
    required int price,
  }) {
    return _asOwner(actor, (menu) async {
      final single = _singleOf(menu, subcategoryId);
      checkPrice(price);
      final changed = single.flavors.where((f) => f.price != price).toList();
      for (final flavor in changed) {
        await (_db.update(_db.flavors)..where((t) => t.id.equals(flavor.id)))
            .write(FlavorsCompanion(
                price: Value(price), updatedAt: Value(_now())));
        await _audit(actor, 'change_price', 'flavors', flavor.id,
            single.labelOf(flavor),
            before: {'price': flavor.price}, after: {'price': price});
      }
      return changed.length;
    });
  }

  /// Harga paket. Boleh lebih mahal dari satuan; lihat
  /// [BundleWithItems.priceCheck].
  Future<void> setBundlePrice({
    required User actor,
    required String bundleId,
    required int price,
  }) {
    return _asOwner(actor, (menu) {
      for (final b in menu.bundles) {
        if (b.product.id == bundleId) {
          return _setBundlePrice(actor, b.product, price);
        }
      }
      throw const AppException('Paket tidak ditemukan.');
    });
  }

  /// Berhenti jual atau jual lagi. Status sub kategori dan rasanya sendiri
  /// tidak berubah, jadi kembali seperti semula saat dijual lagi.
  Future<void> setCategoryActive({
    required User actor,
    required String categoryId,
    required bool active,
  }) {
    return _asOwner(actor, (menu) async {
      final category = _categoryOf(menu, categoryId).category;
      if (category.isActive == active) return;
      await (_db.update(_db.categories)..where((t) => t.id.equals(categoryId)))
          .write(CategoriesCompanion(
              isActive: Value(active), updatedAt: Value(_now())));
      await _auditActive(
          actor, 'categories', categoryId, category.name, active);
    });
  }

  /// Seperti [setCategoryActive], untuk satu sub kategori.
  Future<void> setSubcategoryActive({
    required User actor,
    required String subcategoryId,
    required bool active,
  }) {
    return _asOwner(actor, (menu) async {
      final single = _singleOf(menu, subcategoryId);
      final product = single.product;
      if (product.isActive == active) return;
      await (_db.update(_db.products)..where((t) => t.id.equals(product.id)))
          .write(ProductsCompanion(
              isActive: Value(active), updatedAt: Value(_now())));
      await _auditActive(
          actor, 'products', product.id, single.fullName, active);
    });
  }

  /// Seperti [setCategoryActive], untuk satu rasa. Beda dengan tanda habis,
  /// yang hanya berlaku hari ini.
  Future<void> setFlavorActive({
    required User actor,
    required String flavorId,
    required bool active,
  }) {
    return _asOwner(actor, (menu) async {
      final (single, flavor) = _flavorOf(menu, flavorId);
      if (flavor.isActive == active) return;
      await (_db.update(_db.flavors)..where((t) => t.id.equals(flavorId)))
          .write(FlavorsCompanion(
              isActive: Value(active), updatedAt: Value(_now())));
      await _auditActive(actor, 'flavors', flavorId,
          single.labelOf(flavor), active);
    });
  }

  Future<T> _asOwner<T>(
          User actor, Future<T> Function(FullMenu menu) action) =>
      _db.transaction(() async {
        await _auth.requireOwner(actor.id);
        return action(await load());
      });

  /// Menjaga aturan stok rasa setelah rasa ditambah, pindah, atau berganti
  /// nama: setiap rasa di kategori tanpa stok induk punya stok sendiri, dan nama
  /// stok milik rasa selalu sama dengan labelnya. Id-nya diturunkan dari id rasa
  /// supaya sama di semua perangkat.
  Future<void> _syncFlavorStocks() async {
    final menu = await load();
    final now = _now();
    final names = {
      for (final i in await _db.select(_db.stockItems).get()) i.id: i.name,
    };
    for (final single in menu.singles) {
      for (final flavor in single.flavors) {
        if (flavor.stockItemId == null && single.category.stockItemId != null) {
          continue;
        }
        final id = flavor.stockItemId ?? menuId('stock', flavor.id);
        final label = single.labelOf(flavor);
        if (!names.containsKey(id)) {
          await _db.into(_db.stockItems).insert(StockItemsCompanion.insert(
              id: id, name: label, createdAt: now, updatedAt: now));
        } else if (names[id] != label) {
          await (_db.update(_db.stockItems)..where((t) => t.id.equals(id)))
              .write(StockItemsCompanion(
                  name: Value(label), updatedAt: Value(now)));
        }
        if (flavor.stockItemId == null) {
          await (_db.update(_db.flavors)..where((t) => t.id.equals(flavor.id)))
              .write(FlavorsCompanion(
                  stockItemId: Value(id), updatedAt: Value(now)));
        }
      }
    }
  }

  Future<Product> _insertSubcategory(
      FullMenu menu, String categoryId, String name) {
    final now = _now();
    return _db.into(_db.products).insertReturning(ProductsCompanion.insert(
          id: newId(),
          kind: 'single',
          categoryId: Value(categoryId),
          name: name,
          sortOrder: Value(_next([
            for (final s in menu.singles) s.product.sortOrder,
            for (final b in menu.bundles) b.product.sortOrder,
          ])),
          createdAt: now,
          updatedAt: now,
        ));
  }

  Future<void> _auditSubcategory(User actor, Product product, String name) =>
      _audit(actor, 'add_subcategory', 'products', product.id, name,
          after: {'name': product.name, 'category_id': product.categoryId});

  /// Mengganti nama [category], [single], atau keduanya menjadi [name].
  Future<void> _rename(User actor, String name,
      {CategoryMenu? category, SingleWithFlavors? single}) async {
    final now = _now();
    final changed = <String>{};
    Future<void> log(String entity, String id, String old) async {
      if (entity != 'stock_items') changed.add(id);
      await _audit(actor, 'rename', entity, id, name,
          before: {'name': old}, after: {'name': name});
    }

    if (category?.category case final c? when c.name != name) {
      await (_db.update(_db.categories)..where((t) => t.id.equals(c.id)))
          .write(CategoriesCompanion(name: Value(name), updatedAt: Value(now)));
      await log('categories', c.id, c.name);
      if (c.stockItemId case final stockItemId?) {
        final query = _db.stockItems.id.equals(stockItemId);
        final old = await (_db.select(_db.stockItems)..where((_) => query))
            .getSingle();
        await (_db.update(_db.stockItems)..where((_) => query)).write(
            StockItemsCompanion(name: Value(name), updatedAt: Value(now)));
        await log('stock_items', stockItemId, old.name);
      }
      // Nama lengkap semua sub kategorinya ikut berubah.
      changed.addAll(category!.singles.map((s) => s.product.id));
    }
    if (single?.product case final p? when p.name != name) {
      await (_db.update(_db.products)..where((t) => t.id.equals(p.id)))
          .write(ProductsCompanion(name: Value(name), updatedAt: Value(now)));
      await log('products', p.id, p.name);
    }
    if (changed.isEmpty) return;
    await _checkNames(changed);
    await _syncFlavorStocks();
  }

  Map<String, Object?> _flavorDetail(SingleWithFlavors single, Flavor flavor) =>
      {
        'name': flavor.name,
        'price': flavor.price,
        'color': flavor.color,
        'subcategory': single.fullName,
        'subcategory_id': single.product.id,
      };

  Future<void> _setBundlePrice(User actor, Product bundle, int price) async {
    checkPrice(price);
    if (bundle.price == price) return;
    await (_db.update(_db.products)..where((t) => t.id.equals(bundle.id)))
        .write(ProductsCompanion(price: Value(price), updatedAt: Value(_now())));
    await _audit(actor, 'change_price', 'products', bundle.id, bundle.name,
        before: {'price': bundle.price}, after: {'price': price});
  }

  CategoryMenu _categoryOf(FullMenu menu, String id) =>
      menu.categories.where((c) => c.category.id == id).firstOrNull ??
      (throw const AppException('Kategori tidak ditemukan.'));

  SingleWithFlavors _singleOf(FullMenu menu, String id) =>
      menu.singles
          .where((s) => s.product.id == id)
          .firstOrNull ??
      (throw const AppException('Sub kategori tidak ditemukan.'));

  (SingleWithFlavors, Flavor) _flavorOf(FullMenu menu, String id) {
    for (final single in menu.singles) {
      for (final flavor in single.flavors) {
        if (flavor.id == id) return (single, flavor);
      }
    }
    throw const AppException('Rasa tidak ditemukan.');
  }

  /// Menolak nama kembar milik yang baru diubah ([changed], id kategori, sub
  /// kategori, atau rasa). Dipanggil setelah perubahannya ditulis, jadi yang
  /// diperiksa persis nama yang akan tampil; penolakan membatalkan semuanya.
  ///
  /// Kategori, sub kategori (nama lengkap dan label tab), dan paket memakai satu
  /// daftar nama, karena semuanya tampil berdampingan di tab, struk, dan
  /// laporan. Rasa cukup berbeda di dalam sub kategorinya.
  Future<void> _checkNames(Set<String> changed) async {
    final menu = await load();
    // partOf: kategorinya, bila memang boleh bernama sama.
    final names = <({String id, String name, bool active, String? partOf})>[
      (id: '', name: 'Paket', active: true, partOf: null),
      for (final BundleWithItems(product: p) in menu.bundles)
        (id: p.id, name: p.name, active: p.isActive, partOf: null),
      for (final CategoryMenu(category: c, :singles) in menu.categories) ...[
        (id: c.id, name: c.name, active: c.isActive, partOf: null),
        for (final s in singles)
          for (final name in {if (c.separateTabs) s.name, s.fullName})
            (
              id: s.product.id,
              name: name,
              active: c.isActive && s.product.isActive,
              partOf: !c.separateTabs || singles.length == 1 ? c.id : null,
            ),
      ],
    ];
    for (final a in names.where((n) => changed.contains(n.id))) {
      final same = names.where((b) =>
          b.id != a.id &&
          b.id != a.partOf &&
          b.partOf != a.id &&
          nameKey(b.name) == nameKey(a.name));
      if (same.isNotEmpty) {
        throw AppException(_takenMessage(a.name, same.any((b) => b.active)));
      }
    }

    // Yang dibandingkan labelnya, jadi di Topping "Topping Keju" sama dengan
    // "Keju".
    for (final s in menu.singles) {
      for (final a in s.flavors) {
        if (!changed.contains(a.id) && !changed.contains(s.product.id)) continue;
        for (final b in s.flavors) {
          if (a.id != b.id &&
              nameKey(s.labelOf(a)) == nameKey(s.labelOf(b))) {
            throw AppException(_takenMessage(a.name, b.isActive));
          }
        }
      }
    }
  }

  String _takenMessage(String name, bool active) => active
      ? 'Nama "$name" sudah dipakai.'
      : 'Nama "$name" sudah dipakai menu yang berhenti dijual. '
          'Pilih "Jual lagi" di menu itu.';

  void _checkColor(int color) {
    if (!flavorPalette.any((c) => c.argb == color)) {
      throw const AppException('Pilih warna dari daftar.');
    }
  }

  int _next(Iterable<int> sortOrders) =>
      sortOrders.fold(-1, (max, o) => o > max ? o : max) + 1;

  Future<void> _auditActive(
          User actor, String entity, String id, String name, bool active) =>
      _audit(actor, active ? 'resume_selling' : 'stop_selling', entity, id,
          name,
          before: {'is_active': !active}, after: {'is_active': active});

  Future<void> _audit(
          User actor, String action, String entity, String id, String name,
          {Map<String, Object?>? before, required Map<String, Object?> after}) =>
      _db.into(_db.auditLog).insert(AuditLogCompanion.insert(
            id: newId(),
            userId: Value(actor.id),
            action: action,
            entity: entity,
            entityId: Value(id),
            detail: Value(
                jsonEncode({'name': name, 'old': before, 'new': after})),
            createdAt: _now(),
          ));
}
