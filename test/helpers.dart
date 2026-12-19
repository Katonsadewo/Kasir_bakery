import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/app_exception.dart';
import 'package:kasir_donat/core/ids.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/repositories/auth_repository.dart';
import 'package:kasir_donat/data/repositories/device_repository.dart';
import 'package:kasir_donat/data/repositories/report_repository.dart';
import 'package:kasir_donat/data/repositories/sales_repository.dart';
import 'package:kasir_donat/data/repositories/settings_repository.dart';
import 'package:kasir_donat/data/repositories/shift_repository.dart';
import 'package:kasir_donat/data/repositories/stock_repository.dart';
import 'package:kasir_donat/domain/availability.dart';
import 'package:kasir_donat/domain/cart.dart';

/// Database contoh dengan menu awal, owner Katon, dan kasir Sari.
class TestShop {
  TestShop._(this.db);

  final AppDatabase db;

  /// 2026-12-19 12.00 WIB.
  int now = DateTime.utc(2026, 12, 19, 5).millisecondsSinceEpoch;

  late final auth = AuthRepository(db, clock: () => now);
  late final shifts = ShiftRepository(db, clock: () => now);
  late final stock = StockRepository(db, clock: () => now);
  late final sales = SalesRepository(db, clock: () => now);
  late final reports = ReportRepository(db, clock: () => now);
  late final settings = SettingsRepository(db);
  late final device = DeviceRepository(db, clock: () => now);
  late final User owner, sari;
  late final Map<String, Product> products;

  /// Kunci = nama lengkap, misal "Topping Oreo".
  late final Map<String, Flavor> flavors;

  static Future<TestShop> open([AppDatabase? db]) async {
    final shop = TestShop._(db ?? AppDatabase(NativeDatabase.memory()));
    shop.owner = await shop.auth.createFirstOwner(name: 'Katon', pin: '1234');
    shop.sari = await shop.auth.addUser(
        actor: shop.owner, name: 'Sari', role: roleCashier, pin: '1111');
    final products = await shop.db.select(shop.db.products).get();
    shop.products = {for (final p in products) p.name: p};
    final byId = {for (final p in products) p.id: p};
    shop.flavors = {
      for (final f in await shop.db.select(shop.db.flavors).get())
        flavorLabel(byId[f.productId]!.name, f.name): f,
    };
    return shop;
  }

  Product productOf(String flavor) =>
      products.values.firstWhere((p) => p.id == flavors[flavor]!.productId);

  /// Produksi atau koreksi per stok induk: Donat, Bomboloni.
  Future<void> produce(Map<String, int> changes) => stock.addProduction(
        actor: owner,
        changes: counts(changes),
      );

  Future<StockLevel> level(String stockItem) async =>
      (await stock.levels('2026-12-19'))[menuId('stock', stockItem)]!;

  Future<void> markSoldOut(String flavor, {bool soldOut = true, User? actor}) =>
      stock.setFlavorSoldOut(
          actor: actor ?? sari,
          flavorId: flavors[flavor]!.id,
          soldOut: soldOut);

  CartFlavor pick(String name, int qty) => CartFlavor(
        flavorId: flavors[name]!.id,
        productId: flavors[name]!.productId,
        name: name,
        qty: qty,
      );

  CartLine single(String flavor, int qty, {String? id}) {
    final product = productOf(flavor);
    return CartLine(
      id: id ?? newId(),
      productId: product.id,
      productName: product.name,
      unitPrice: product.price,
      isBundle: false,
      flavors: [pick(flavor, qty)],
    );
  }

  CartLine bundle(String name, Map<String, int> picks, {String? id}) {
    final product = products[name]!;
    return CartLine(
      id: id ?? newId(),
      productId: product.id,
      productName: product.name,
      unitPrice: product.price,
      isBundle: true,
      flavors: [for (final e in picks.entries) pick(e.key, e.value)],
    );
  }

  Cart cart(List<CartLine> lines) => Cart(id: newId(), lines: lines);

  Future<String> sell(
    List<CartLine> lines, {
    PaymentInput payment = const PaymentInput.qris(),
    User? cashier,
  }) =>
      sales.checkout(
          cashier: cashier ?? sari, cart: cart(lines), payment: payment);

  /// Nama stok induk -> jumlah menjadi id stok induk -> jumlah.
  Map<String, int> counts(Map<String, int> byName) =>
      byName.map((name, qty) => MapEntry(menuId('stock', name), qty));

  Future<User> addCashier(String name, String pin) =>
      auth.addUser(actor: owner, name: name, role: roleCashier, pin: pin);

  /// Void yang benar bila tidak ada yang diganti.
  Future<void> voidSale(
    String saleId, {
    User? actor,
    User? approver,
    String pin = '1234',
    String reason = 'Salah input',
  }) =>
      sales.voidSale(
        actor: actor ?? sari,
        saleId: saleId,
        ownerId: (approver ?? owner).id,
        pin: pin,
        reason: reason,
      );

  /// Langsung di database, melewati aturan ganti peran.
  Future<void> forceRole(DeviceRole role) =>
      (db.update(db.appSettings)..where((t) => t.key.equals('device_role')))
          .write(AppSettingsCompanion(value: Value(role.name)));

  Future<List<AuditLogData>> audit(String action) => (db.select(db.auditLog)
        ..where((t) => t.action.equals(action)))
      .get();
}

/// Epoch ms untuk jam WIB di bulan Desember 2026.
int wib(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour - 7, minute).millisecondsSinceEpoch;

/// AppException yang pesannya memuat [text].
Matcher throwsApp([String text = '']) => throwsA(
    isA<AppException>().having((e) => e.message, 'message', contains(text)));
