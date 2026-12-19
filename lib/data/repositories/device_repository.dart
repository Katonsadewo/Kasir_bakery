import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/app_exception.dart';
import '../../core/ids.dart';
import '../../core/time.dart';
import '../app_database.dart';
import 'auth_repository.dart';
import 'settings_repository.dart';

/// Kasir: boleh menjual. Stok: hanya mencatat stok dan melihat laporan.
/// Nama enum = nilai device_role di database.
enum DeviceRole { cashier, stock }

/// Peran perangkat ini. Hanya satu perangkat yang boleh menjadi kasir.
class DeviceRepository {
  DeviceRepository(
    this._db, {
    int Function() clock = nowMs,
    Future<void> Function()? waitForCart,
  })  : _now = clock,
        _waitForCart = waitForCart,
        _auth = AuthRepository(_db, clock: clock);

  final AppDatabase _db;
  final int Function() _now;
  final AuthRepository _auth;

  /// Menunggu perubahan keranjang yang masih disimpan.
  final Future<void> Function()? _waitForCart;

  static const _roleKey = 'device_role';

  SimpleSelectStatement<$AppSettingsTable, AppSetting> get _roleQuery =>
      _db.select(_db.appSettings)..where((t) => t.key.equals(_roleKey));

  Stream<DeviceRole> watchRole() => _roleQuery
      .watchSingle()
      .map((row) => DeviceRole.values.byName(row.value));

  Future<DeviceRole> role() async =>
      DeviceRole.values.byName((await _roleQuery.getSingle()).value);

  /// Melempar bila ini perangkat stok. [action] misal "membuka shift".
  Future<void> requireCashier(String action) async {
    if (await role() != DeviceRole.cashier) {
      throw AppException('Perangkat ini sedang menjadi perangkat stok, '
          'jadi tidak bisa $action.');
    }
  }

  /// Mengganti peran dengan persetujuan owner [ownerId] lewat [pin]. Shift
  /// harus sudah ditutup dan keranjang kosong.
  Future<void> changeRole({
    required User actor,
    required String ownerId,
    required String pin,
    required DeviceRole role,
  }) async {
    // Di luar transaksi; lihat AuthRepository.verifyOwnerPin.
    await _auth.verifyOwnerPin(ownerId: ownerId, pin: pin);
    await _waitForCart?.call();
    await _db.transaction(() async {
      await _auth.requireOwner(ownerId);
      await _auth.requireActive(actor.id);
      final from = await this.role();
      if (from == role) {
        throw const AppException('Perangkat ini sudah memakai peran itu.');
      }
      final open = await (_db.select(_db.shifts)
            ..where((t) => t.status.equals('open'))
            ..limit(1))
          .get();
      if (open.isNotEmpty) {
        throw const AppException(
            'Masih ada shift terbuka. Tutup dulu sebelum mengganti peran.');
      }
      if (await SettingsRepository(_db).cartDraft() != null) {
        throw const AppException(
            'Masih ada pesanan yang belum dibayar. Selesaikan atau kosongkan dulu.');
      }

      await (_db.update(_db.appSettings)..where((t) => t.key.equals(_roleKey)))
          .write(AppSettingsCompanion(value: Value(role.name)));
      await _db.into(_db.auditLog).insert(AuditLogCompanion.insert(
            id: newId(),
            userId: Value(ownerId),
            action: 'change_device_role',
            entity: 'app_settings',
            entityId: const Value(_roleKey),
            detail: Value(jsonEncode({
              'actor_id': actor.id,
              'device_id': await SettingsRepository(_db).deviceId(),
              'from': from.name,
              'to': role.name,
            })),
            createdAt: _now(),
          ));
    });
  }
}
