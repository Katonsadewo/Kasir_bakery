import '../../core/app_exception.dart';
import '../../domain/cart.dart';
import '../app_database.dart';
import 'auth_repository.dart';

/// Pengaturan dan draf yang hanya berlaku di perangkat ini.
class SettingsRepository {
  SettingsRepository(this._db);

  final AppDatabase _db;

  static const defaultStoreName = 'Toko Donat';
  static const _storeNameKey = 'store_name';
  static const _cartDraftKey = 'cart_draft';

  Future<String> deviceId() async => (await _read('device_id'))!;

  Future<String> storeName() async =>
      await _read(_storeNameKey) ?? defaultStoreName;

  Stream<String> watchStoreName() => (_db.select(_db.appSettings)
        ..where((t) => t.key.equals(_storeNameKey)))
      .watchSingleOrNull()
      .map((row) => row?.value ?? defaultStoreName);

  Future<void> setStoreName({required User actor, required String name}) async {
    if (!actor.isOwner) {
      throw const AppException('Hanya owner yang boleh mengganti nama toko.');
    }
    final clean = name.trim();
    if (clean.isEmpty) throw const AppException('Nama toko wajib diisi.');
    await _write(_storeNameKey, clean);
  }

  /// Keranjang yang belum dibayar, supaya tidak hilang bila aplikasi tertutup.
  /// Null bila tidak ada, kosong, rusak, atau ternyata sudah dibayar.
  Future<Cart?> cartDraft() async {
    final json = await _read(_cartDraftKey);
    final cart = json == null ? null : Cart.tryDecode(json);
    if (cart == null || cart.isEmpty) return null;
    final paid = await (_db.select(_db.sales)
          ..where((t) => t.id.equals(cart.id)))
        .getSingleOrNull();
    return paid == null ? cart : null;
  }

  /// Keranjang kosong berarti drafnya dihapus.
  Future<void> saveCartDraft(Cart cart) => cart.isEmpty
      ? clearCartDraft()
      : _write(_cartDraftKey, cart.encode());

  Future<void> clearCartDraft() async {
    await (_db.delete(_db.appSettings)
          ..where((t) => t.key.equals(_cartDraftKey)))
        .go();
  }

  Future<String?> _read(String key) async {
    final row = await (_db.select(_db.appSettings)
          ..where((t) => t.key.equals(key)))
        .getSingleOrNull();
    return row?.value;
  }

  Future<void> _write(String key, String value) async {
    await _db.into(_db.appSettings).insertOnConflictUpdate(
        AppSettingsCompanion.insert(key: key, value: value));
  }
}
