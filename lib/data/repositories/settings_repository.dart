import '../../core/app_exception.dart';
import '../app_database.dart';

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

  Future<void> setStoreName(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) throw const AppException('Nama toko wajib diisi.');
    await _write(_storeNameKey, clean);
  }

  /// Keranjang yang belum dibayar, supaya tidak hilang bila aplikasi tertutup.
  Future<String?> cartDraft() => _read(_cartDraftKey);

  Future<void> saveCartDraft(String json) => _write(_cartDraftKey, json);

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
