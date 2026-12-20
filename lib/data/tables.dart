import 'package:drift/drift.dart';

// Skema mengikuti PRD. Semua PK = UUID teks, uang = INTEGER rupiah,
// waktu = epoch ms UTC, business_date = YYYY-MM-DD (WIB).

class Users extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get role => text()(); // owner | cashier
  TextColumn get pinHash => text()();
  TextColumn get pinSalt => text()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Stok induk sebuah kategori (Donat, Bomboloni), atau stok milik satu rasa di
/// menu lain. Namanya selalu mengikuti nama kategori atau label rasanya.
class StockItems extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// Catatan sebelum tanggal bisnis ini tidak ikut dihitung ke stok sekarang,
  /// karena dulu stok mulai dari 0 tiap hari. Null = semua dihitung.
  TextColumn get carryFrom => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Donat, Bomboloni, atau menu lain.
@DataClassName('Category')
class Categories extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();

  /// Stok induk untuk semua rasa di dalamnya. Null = tiap rasa punya stok
  /// sendiri; lihat [Flavors.stockItemId].
  TextColumn get stockItemId =>
      text().nullable().references(StockItems, #id)();

  /// Di kasir tiap sub kategori mendapat tab sendiri, bukan satu tab bersama.
  BoolColumn get separateTabs =>
      boolean().withDefault(const Constant(false))();

  /// Bentuk gambar semua rasanya: donut | filled | bread | cake | other. Dibaca
  /// lewat FlavorShape.parse.
  TextColumn get shape => text().withDefault(const Constant('other'))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Sub kategori (single) atau paket (bundle).
class Products extends Table {
  TextColumn get id => text()();
  TextColumn get kind => text()(); // single | bundle

  /// Wajib untuk single, null untuk bundle.
  TextColumn get categoryId =>
      text().nullable().references(Categories, #id)();

  /// Sub kategori: nama pendek, misal "Topping"; lihat subcategoryFullName.
  TextColumn get name => text()();

  /// Wajib untuk bundle, null untuk single karena harganya per rasa.
  IntColumn get price => integer().nullable()();
  TextColumn get photoPath => text().nullable()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
        "CHECK ((kind = 'single') = (category_id IS NOT NULL))",
        "CHECK ((kind = 'bundle') = (price IS NOT NULL))",
      ];
}

@TableIndex(name: 'idx_flavors_product_active', columns: {#productId, #isActive})
class Flavors extends Table {
  TextColumn get id => text()();
  TextColumn get productId => text().references(Products, #id)();

  /// Stok milik rasa ini sendiri, dipakai bila kategorinya tanpa stok induk.
  /// Tetap terisi setelah rasanya pindah ke Donat atau Bomboloni.
  TextColumn get stockItemId =>
      text().nullable().references(StockItems, #id)();
  TextColumn get name => text()();
  IntColumn get price => integer()(); // per pcs
  IntColumn get color => integer()(); // ARGB
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
  IntColumn get createdAt => integer()();
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class BundleItems extends Table {
  TextColumn get bundleId => text().references(Products, #id)();
  TextColumn get productId => text().references(Products, #id)();
  IntColumn get qty => integer()();

  @override
  Set<Column> get primaryKey => {bundleId, productId};
}

class Shifts extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().references(Users, #id)();
  IntColumn get openedAt => integer()();
  IntColumn get closedAt => integer().nullable()();
  IntColumn get openingCash => integer()();
  IntColumn get expectedCash => integer().nullable()();
  IntColumn get countedCash => integer().nullable()();
  IntColumn get cashDifference => integer().nullable()();
  TextColumn get status => text()(); // open | closed

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_sales_business_date', columns: {#businessDate})
@TableIndex(name: 'idx_sales_shift', columns: {#shiftId})
@TableIndex(name: 'idx_sales_status', columns: {#status})
class Sales extends Table {
  TextColumn get id => text()();
  TextColumn get receiptNo => text().unique()();
  TextColumn get shiftId => text().references(Shifts, #id)();
  TextColumn get cashierId => text().references(Users, #id)();
  TextColumn get deviceId => text()();
  TextColumn get businessDate => text()();
  IntColumn get createdAt => integer()();
  IntColumn get subtotal => integer()();
  IntColumn get discountAmount => integer().withDefault(const Constant(0))();
  IntColumn get total => integer()();
  TextColumn get status => text()(); // completed | voided
  TextColumn get voidReason => text().nullable()();
  TextColumn get voidedBy => text().nullable()();
  IntColumn get voidedAt => integer().nullable()();
  TextColumn get note => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_sale_items_sale', columns: {#saleId})
class SaleItems extends Table {
  TextColumn get id => text()();
  TextColumn get saleId => text().references(Sales, #id)();
  TextColumn get productId => text().references(Products, #id)();
  TextColumn get productName => text()();
  IntColumn get unitPrice => integer()();
  IntColumn get qty => integer()();
  IntColumn get lineTotal => integer()();
  TextColumn get note => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_sif_sale_item', columns: {#saleItemId})
@TableIndex(name: 'idx_sif_flavor', columns: {#flavorId})
// Memuat qty, supaya stok dari semua tanggal dijumlahkan dari indeks saja.
@TableIndex(
    name: 'idx_sif_stock_date', columns: {#stockItemId, #businessDate, #qty})
class SaleItemFlavors extends Table {
  TextColumn get id => text()();
  TextColumn get saleItemId => text().references(SaleItems, #id)();
  TextColumn get flavorId => text().references(Flavors, #id)();
  TextColumn get flavorName => text()(); // salinan, mis. "Topping Oreo"

  /// Salinan stok yang dipakai saat dijual, supaya riwayat stok tidak ikut
  /// berubah bila menu diubah. Null hanya pada penjualan lama menu lain, dari
  /// sebelum semua menu punya stok.
  TextColumn get stockItemId =>
      text().nullable().references(StockItems, #id)();

  /// Salinan sales.business_date, yang tidak pernah berubah.
  TextColumn get businessDate => text()();
  IntColumn get qty => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

@TableIndex(name: 'idx_payments_sale', columns: {#saleId})
class Payments extends Table {
  TextColumn get id => text()();
  TextColumn get saleId => text().references(Sales, #id)();
  TextColumn get method => text()(); // cash | qris
  IntColumn get amount => integer()();
  IntColumn get cashReceived => integer().nullable()();
  IntColumn get changeAmount => integer().nullable()();
  TextColumn get reference => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Hanya ditambah, tidak pernah ditimpa. Stok sekarang = semua produksi -
/// dibuang + penyesuaian di sini, dikurangi yang terjual di [SaleItemFlavors].
@TableIndex(
    name: 'idx_stock_days_item_date', columns: {#stockItemId, #businessDate})
class StockDays extends Table {
  TextColumn get id => text()();
  TextColumn get stockItemId => text().references(StockItems, #id)();
  TextColumn get businessDate => text()();

  /// Produksi, atau koreksi salah ketik (boleh minus).
  IntColumn get producedQty => integer().withDefault(const Constant(0))();
  IntColumn get discardedQty => integer().withDefault(const Constant(0))();

  /// Sisa yang dihitung kasir saat tutup shift, dan selisihnya dengan stok saat
  /// itu. Hitungan lama tanpa selisih hanya catatan.
  IntColumn get leftoverQty => integer().nullable()();
  IntColumn get adjustmentQty => integer().nullable()();
  TextColumn get deviceId => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Rasa yang ditandai habis untuk satu hari walau stok induknya masih ada.
/// Hanya ditambah; entri terbaru per rasa dan tanggal yang berlaku.
@TableIndex(
    name: 'idx_flavor_marks_date_flavor', columns: {#businessDate, #flavorId})
class FlavorMarks extends Table {
  TextColumn get id => text()();
  TextColumn get flavorId => text().references(Flavors, #id)();
  TextColumn get businessDate => text()();
  TextColumn get status => text()(); // sold_out | available
  TextColumn get userId => text().references(Users, #id)();
  TextColumn get deviceId => text()();
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class AuditLog extends Table {
  TextColumn get id => text()();
  TextColumn get userId => text().nullable()();
  TextColumn get action => text()();
  TextColumn get entity => text()();
  TextColumn get entityId => text().nullable()();
  TextColumn get detail => text().nullable()(); // JSON teks
  IntColumn get createdAt => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

class SyncOutbox extends Table {
  TextColumn get id => text()();
  TextColumn get entity => text()();
  TextColumn get entityId => text()();
  TextColumn get operation => text()(); // upsert | delete
  TextColumn get payload => text()();
  IntColumn get createdAt => integer()();
  IntColumn get syncedAt => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Pengaturan lokal per perangkat: device_id, device_role (cashier | stock).
class AppSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}
