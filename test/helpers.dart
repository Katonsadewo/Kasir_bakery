import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/app_exception.dart';
import 'package:kasir_donat/core/ids.dart';
import 'package:kasir_donat/core/time.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/repositories/auth_repository.dart';
import 'package:kasir_donat/data/repositories/device_repository.dart';
import 'package:kasir_donat/data/repositories/menu_repository.dart';
import 'package:kasir_donat/data/repositories/report_repository.dart';
import 'package:kasir_donat/data/repositories/sales_repository.dart';
import 'package:kasir_donat/data/repositories/settings_repository.dart';
import 'package:kasir_donat/data/repositories/shift_repository.dart';
import 'package:kasir_donat/data/repositories/stock_repository.dart';
import 'package:kasir_donat/domain/availability.dart';
import 'package:kasir_donat/domain/cart.dart';
import 'package:kasir_donat/domain/menu.dart';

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
  late final menu = MenuRepository(db, clock: () => now);
  late final settings = SettingsRepository(db);
  late final device = DeviceRepository(db, clock: () => now);
  late final User owner, sari;

  /// Kunci = nama lengkap, misal "Donat Topping" atau "Paket 3 Topping".
  late Map<String, Product> products;
  late Map<String, SingleWithFlavors> singles;

  /// Kunci = nama lengkap, misal "Topping Oreo".
  late Map<String, Flavor> flavors;

  static Future<TestShop> open([AppDatabase? db]) async {
    final shop = TestShop._(db ?? AppDatabase(NativeDatabase.memory()));
    shop.owner = await shop.auth.createFirstOwner(name: 'Katon', pin: '1234');
    shop.sari = await shop.auth.addUser(
        actor: shop.owner, name: 'Sari', role: roleCashier, pin: '1111');
    await shop.readMenu();
    return shop;
  }

  /// Membaca ulang isi menu setelah diubah.
  Future<void> readMenu() async {
    final all = await menu.load();
    singles = {for (final s in all.singles) s.fullName: s};
    products = {
      for (final s in all.singles) s.fullName: s.product,
      for (final b in all.bundles) b.product.name: b.product,
    };
    flavors = {
      for (final s in all.singles)
        for (final f in s.flavors) s.labelOf(f): f,
    };
  }

  /// Menu lain dengan satu rasa, yang stoknya sendiri diisi [stock].
  Future<void> addSaltbread({int stock = 0}) async {
    final product = await menu.addCategory(actor: owner, name: 'Saltbread');
    await menu.addFlavor(
        actor: owner,
        subcategoryId: product.id,
        name: 'Original',
        price: 15000,
        color: defaultFlavorColor);
    await readMenu();
    if (stock > 0) await produce({'Saltbread Original': stock});
  }

  SingleWithFlavors singleOf(String flavor) => singles.values
      .firstWhere((s) => s.product.id == flavors[flavor]!.productId);

  /// Produksi atau koreksi per nama stok, misal Donat atau Saltbread Original.
  Future<void> produce(Map<String, int> changes) => stock.addProduction(
        actor: owner,
        changes: counts(changes),
      );

  Future<StockLevel> level(String stockItem) async =>
      (await stock.levels(businessDateOf(now)))[_stockId(stockItem)]!;

  Future<void> discard(Map<String, int> quantities) =>
      stock.discard(actor: sari, quantities: counts(quantities));

  /// Menutup shift yang terbuka dengan kas pas. [leftovers] per nama stok.
  Future<ClosedShift> close(Map<String, int> leftovers, {User? actor}) async {
    final shift = (await shifts.watchOpenShift().first)!.shift;
    return shifts.closeShift(
      actor: actor ?? owner,
      shiftId: shift.id,
      countedCash: (await shifts.summaryOf(shift.id)).expectedCash,
      leftovers: counts(leftovers),
    );
  }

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
    final single = singleOf(flavor);
    return CartLine(
      id: id ?? newId(),
      productId: single.product.id,
      productName: single.fullName,
      unitPrice: flavors[flavor]!.price,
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
      unitPrice: product.price!,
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

  /// Nama stok -> jumlah menjadi id stok -> jumlah. Setelah menu diubah, baca
  /// ulang dulu dengan [readMenu].
  Map<String, int> counts(Map<String, int> byName) =>
      byName.map((name, qty) => MapEntry(_stockId(name), qty));

  String _stockId(String name) =>
      flavors[name]?.stockItemId ?? menuId('stock', name);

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
