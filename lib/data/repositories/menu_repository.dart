import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/app_exception.dart';
import '../../core/ids.dart';
import '../../core/time.dart';
import '../../domain/availability.dart';
import '../../domain/cart.dart';
import '../../domain/menu.dart';
import '../app_database.dart';
import 'auth_repository.dart';

/// Satu sub kategori beserta rasanya.
class SingleWithFlavors {
  const SingleWithFlavors(this.product, this.flavors, {required this.category});

  final Product product;
  final List<Flavor> flavors;
  final Category category;

  /// Nama pendek untuk tampilan, misal "Topping".
  String get name => subcategoryName(category.name, product.name);

  /// Tampil di kasir: sub kategori dan kategorinya aktif, dan ada rasa aktif.
  bool get onSale =>
      category.isActive && product.isActive && flavors.any((f) => f.isActive);
}

/// Satu kategori beserta semua sub kategorinya.
class CategoryMenu {
  const CategoryMenu(this.category, this.singles);

  final Category category;
  final List<SingleWithFlavors> singles;
}

/// Satu paket beserta isinya (jenis, jumlah, dan rasa aktifnya).
class BundleWithItems {
  const BundleWithItems(this.product, this.items,
      {required this.onSale, required this.singlesTotal});

  final Product product;
  final List<BundleItemInfo> items;

  /// Tampil di kasir: paketnya aktif dan semua isinya dijual.
  final bool onSale;

  /// Total harga isinya bila dibeli satuan sekarang.
  final int singlesTotal;

  /// Isi paket untuk BundleSelection.
  Map<String, int> get needs => {for (final i in items) i.productId: i.qty};

  /// Dibanding beli satuan. [price] = harga yang sedang diketik; tanpa itu
  /// memakai harga tersimpan.
  BundlePriceCheck priceCheck([int? price]) => BundlePriceCheck(
      price: price ?? product.price, singlesTotal: singlesTotal);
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
              name: single.product.name,
              qty: qty,
              flavorIds: [
                for (final f in single.flavors)
                  if (f.isActive) f.id,
              ],
            ),
        ],
        onSale: p.isActive && contents.every((c) => c.single.onSale),
        singlesTotal:
            contents.fold(0, (sum, c) => sum + c.single.product.price * c.qty),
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
              name: s.product.name,
              price: s.product.price,
              isBundle: false,
              onSale: s.category.isActive && s.product.isActive,
            ),
          for (final b in bundles)
            b.product.id: CatalogProduct(
              id: b.product.id,
              name: b.product.name,
              price: b.product.price,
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
                label: flavorLabel(s.product.name, f.name),
                onSale:
                    s.category.isActive && s.product.isActive && f.isActive,
              ),
        },
        stockItemOf: {
          for (final s in singles) s.product.id: s.category.stockItemId,
        },
      ),
    );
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
        showTitles: singles.any((s) => s.name != category.name),
      );
    }
  }

  /// Menambah menu lain (kategori tanpa hitungan stok) beserta satu sub
  /// kategori bernama sama, yang dikembalikan. Baru tampil di kasir setelah
  /// punya rasa.
  Future<Product> addCategory({
    required User actor,
    required String name,
    required int price,
  }) {
    return _asOwner(actor, (menu) async {
      final clean = checkName(name);
      checkPrice(price);
      _checkNameFree(menu, typed: clean, fullName: clean);

      final now = _now();
      final id = newId();
      await _db.into(_db.categories).insert(CategoriesCompanion.insert(
            id: id,
            name: clean,
            sortOrder: Value(
                _next(menu.categories.map((c) => c.category.sortOrder))),
            createdAt: now,
            updatedAt: now,
          ));
      await _audit(actor, 'add_category', 'categories', id, clean,
          after: {'name': clean});
      return _insertSubcategory(actor, menu, id, clean, price);
    });
  }

  /// Menambah sub kategori. Stoknya mengikuti kategori.
  Future<Product> addSubcategory({
    required User actor,
    required String categoryId,
    required String name,
    required int price,
  }) {
    return _asOwner(actor, (menu) async {
      final category = _categoryOf(menu, categoryId).category;
      final clean = checkName(name);
      checkPrice(price);
      final fullName = nameKey(clean) == nameKey(category.name)
          ? category.name
          : subcategoryFullName(category.name, clean);
      _checkNameFree(menu, typed: clean, fullName: fullName);
      return _insertSubcategory(actor, menu, categoryId, fullName, price);
    });
  }

  Future<Flavor> addFlavor({
    required User actor,
    required String subcategoryId,
    required String name,
    required int color,
  }) {
    return _asOwner(actor, (menu) async {
      final single = _singleOf(menu, subcategoryId);
      final clean = checkName(name);
      _checkColor(color);
      _checkFlavorFree(single, clean);

      final now = _now();
      final flavor =
          await _db.into(_db.flavors).insertReturning(FlavorsCompanion.insert(
                id: newId(),
                productId: subcategoryId,
                name: clean,
                color: color,
                sortOrder: Value(_next(single.flavors.map((f) => f.sortOrder))),
                createdAt: now,
                updatedAt: now,
              ));
      await _audit(actor, 'add_flavor', 'flavors', flavor.id,
          flavorLabel(single.product.name, clean),
          after: {'name': clean, 'color': color});
      return flavor;
    });
  }

  /// Transaksi lama tetap memakai nama saat dijual.
  Future<void> updateFlavor({
    required User actor,
    required String flavorId,
    required String name,
    required int color,
  }) {
    return _asOwner(actor, (menu) async {
      final (single, flavor) = _flavorOf(menu, flavorId);
      final clean = checkName(name);
      _checkColor(color);
      _checkFlavorFree(single, clean, exceptId: flavorId);
      if (flavor.name == clean && flavor.color == color) return;

      await (_db.update(_db.flavors)..where((t) => t.id.equals(flavorId)))
          .write(FlavorsCompanion(
              name: Value(clean),
              color: Value(color),
              updatedAt: Value(_now())));
      await _audit(actor, 'update_flavor', 'flavors', flavorId,
          flavorLabel(single.product.name, clean),
          before: {'name': flavor.name, 'color': flavor.color},
          after: {'name': clean, 'color': color});
    });
  }

  /// Harga per pcs sub kategori. Harga paket tidak ikut berubah.
  Future<void> setSubcategoryPrice({
    required User actor,
    required String subcategoryId,
    required int price,
  }) =>
      _asOwner(
          actor,
          (menu) =>
              _setPrice(actor, _singleOf(menu, subcategoryId).product, price));

  /// Harga paket. Boleh lebih mahal dari satuan; lihat
  /// [BundleWithItems.priceCheck].
  Future<void> setBundlePrice({
    required User actor,
    required String bundleId,
    required int price,
  }) {
    return _asOwner(actor, (menu) {
      for (final b in menu.bundles) {
        if (b.product.id == bundleId) return _setPrice(actor, b.product, price);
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
      final product = _singleOf(menu, subcategoryId).product;
      if (product.isActive == active) return;
      await (_db.update(_db.products)..where((t) => t.id.equals(product.id)))
          .write(ProductsCompanion(
              isActive: Value(active), updatedAt: Value(_now())));
      await _auditActive(actor, 'products', product.id, product.name, active);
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
          flavorLabel(single.product.name, flavor.name), active);
    });
  }

  Future<T> _asOwner<T>(
          User actor, Future<T> Function(FullMenu menu) action) =>
      _db.transaction(() async {
        await _auth.requireOwner(actor.id);
        return action(await load());
      });

  Future<Product> _insertSubcategory(User actor, FullMenu menu,
      String categoryId, String fullName, int price) async {
    final now = _now();
    final product =
        await _db.into(_db.products).insertReturning(ProductsCompanion.insert(
              id: newId(),
              kind: 'single',
              categoryId: Value(categoryId),
              name: fullName,
              price: price,
              sortOrder: Value(_next([
                for (final c in menu.categories)
                  for (final s in c.singles) s.product.sortOrder,
                for (final b in menu.bundles) b.product.sortOrder,
              ])),
              createdAt: now,
              updatedAt: now,
            ));
    await _audit(actor, 'add_subcategory', 'products', product.id, fullName,
        after: {'name': fullName, 'price': price, 'category_id': categoryId});
    return product;
  }

  Future<void> _setPrice(User actor, Product product, int price) async {
    checkPrice(price);
    if (product.price == price) return;
    await (_db.update(_db.products)..where((t) => t.id.equals(product.id)))
        .write(ProductsCompanion(price: Value(price), updatedAt: Value(_now())));
    await _audit(actor, 'change_price', 'products', product.id, product.name,
        before: {'price': product.price}, after: {'price': price});
  }

  CategoryMenu _categoryOf(FullMenu menu, String id) =>
      menu.categories.where((c) => c.category.id == id).firstOrNull ??
      (throw const AppException('Kategori tidak ditemukan.'));

  SingleWithFlavors _singleOf(FullMenu menu, String id) =>
      menu.categories
          .expand((c) => c.singles)
          .where((s) => s.product.id == id)
          .firstOrNull ??
      (throw const AppException('Sub kategori tidak ditemukan.'));

  (SingleWithFlavors, Flavor) _flavorOf(FullMenu menu, String id) {
    for (final single in menu.categories.expand((c) => c.singles)) {
      for (final flavor in single.flavors) {
        if (flavor.id == id) return (single, flavor);
      }
    }
    throw const AppException('Rasa tidak ditemukan.');
  }

  /// Nama lengkap dan nama pendek tidak boleh sama dengan kategori, sub
  /// kategori, atau paket mana pun: keduanya tampil di struk, laporan, dan tab,
  /// jadi "Topping" tidak boleh ada di samping "Donat Topping".
  void _checkNameFree(FullMenu menu,
      {required String typed, required String fullName}) {
    final taken = <String, bool>{nameKey('Paket'): true};
    void take(String name, bool active) =>
        taken[nameKey(name)] = active || (taken[nameKey(name)] ?? false);
    for (final CategoryMenu(:category, :singles) in menu.categories) {
      take(category.name, category.isActive);
      for (final SingleWithFlavors(:product) in singles) {
        final active = category.isActive && product.isActive;
        take(product.name, active);
        take(shortProductName(product.name), active);
      }
    }
    for (final BundleWithItems(:product) in menu.bundles) {
      take(product.name, product.isActive);
    }
    for (final name in [fullName, shortProductName(fullName)]) {
      if (taken[nameKey(name)] case final active?) {
        throw AppException(_takenMessage(typed, active));
      }
    }
  }

  /// Yang dibandingkan labelnya, jadi di Topping "Topping Keju" sama dengan
  /// "Keju".
  void _checkFlavorFree(SingleWithFlavors single, String name,
      {String? exceptId}) {
    String key(String flavor) =>
        nameKey(flavorLabel(single.product.name, flavor));
    for (final f in single.flavors) {
      if (f.id != exceptId && key(f.name) == key(name)) {
        throw AppException(_takenMessage(name, f.isActive));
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
