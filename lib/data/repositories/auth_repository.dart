import 'package:drift/drift.dart';

import '../../core/app_exception.dart';
import '../../core/ids.dart';
import '../../core/pin_hasher.dart';
import '../../core/time.dart';
import '../app_database.dart';

const roleOwner = 'owner';
const roleCashier = 'cashier';

extension UserRole on User {
  bool get isOwner => role == roleOwner;
}

/// Pengguna dan login PIN.
class AuthRepository {
  AuthRepository(this._db, {int Function() clock = nowMs}) : _now = clock;

  final AppDatabase _db;
  final int Function() _now;

  static const maxWrongPins = 5;
  static const lockDuration = Duration(seconds: 30);

  /// Semua pengguna, termasuk yang nonaktif. Owner tampil lebih dulu.
  Stream<List<User>> watchUsers() => (_db.select(_db.users)
        ..orderBy([
          (t) => OrderingTerm.desc(t.role),
          (t) => OrderingTerm.asc(t.name),
        ]))
      .watch();

  /// Dipakai sekali, saat aplikasi baru dipasang dan belum ada pengguna.
  Future<User> createFirstOwner({required String name, required String pin}) {
    return _db.transaction(() async {
      final existing = await (_db.select(_db.users)..limit(1)).get();
      if (existing.isNotEmpty) {
        throw const AppException('Akun owner sudah dibuat.');
      }
      return _insertUser(name: name, role: roleOwner, pin: pin);
    });
  }

  Future<User> addUser({
    required User actor,
    required String name,
    required String role,
    required String pin,
  }) {
    return _db.transaction(() async {
      await requireOwner(actor.id);
      return _insertUser(name: name, role: role, pin: pin, actorId: actor.id);
    });
  }

  /// Owner boleh mengganti PIN siapa saja, kasir hanya PIN miliknya.
  Future<void> changePin({
    required User actor,
    required String userId,
    required String pin,
  }) {
    return _db.transaction(() async {
      if (actor.id != userId) await requireOwner(actor.id);
      _checkPin(pin);
      final salt = newPinSalt();
      await (_db.update(_db.users)..where((t) => t.id.equals(userId))).write(
        UsersCompanion(
          pinHash: Value(hashPin(pin, salt)),
          pinSalt: Value(salt),
          updatedAt: Value(_now()),
        ),
      );
      await _clearWrongPins(userId);
      await _audit(actor.id, 'change_pin', userId);
    });
  }

  Future<void> setActive({
    required User actor,
    required String userId,
    required bool active,
  }) {
    return _db.transaction(() async {
      await requireOwner(actor.id);
      if (!active) {
        if (actor.id == userId) {
          throw const AppException('Akun yang sedang dipakai tidak bisa dinonaktifkan.');
        }
        final open = await (_db.select(_db.shifts)
              ..where((t) => t.userId.equals(userId) & t.status.equals('open')))
            .get();
        if (open.isNotEmpty) {
          throw const AppException('Tutup dulu shift pengguna ini.');
        }
      }
      final user = await _userById(userId);
      if (active) await _checkNameFree(user.name, exceptId: userId);
      await (_db.update(_db.users)..where((t) => t.id.equals(userId))).write(
        UsersCompanion(isActive: Value(active), updatedAt: Value(_now())),
      );
      await _audit(actor.id, active ? 'activate_user' : 'deactivate_user', userId);
    });
  }

  /// Mengembalikan pengguna bila PIN benar. Setelah 5 kali salah, login
  /// pengguna itu dikunci 30 detik; hitungannya tetap ada walau aplikasi ditutup.
  Future<User> login({required String userId, required String pin}) async {
    // Dalam transaksi supaya percobaan yang bersamaan tetap terhitung satu per
    // satu. Penolakan dikembalikan, bukan dilempar di dalam transaksi, karena
    // itu akan membatalkan hitungan PIN salahnya.
    final (user, rejection) =
        await _db.transaction(() => _tryPin(userId, pin));
    if (rejection != null) throw AppException(rejection);
    return user;
  }

  /// Persetujuan owner (void, ganti peran) tanpa mengganti sesi. Aturan kunci
  /// dan hitungan PIN salahnya sama dengan [login].
  ///
  /// Jangan dipanggil di dalam transaksi: bila transaksi itu batal, hitungan
  /// PIN salah ikut hilang dan PIN bisa ditebak tanpa batas.
  Future<User> verifyOwnerPin({
    required String ownerId,
    required String pin,
  }) async {
    await requireOwner(ownerId);
    return login(userId: ownerId, pin: pin);
  }

  /// Data terbaru pengguna; melempar bila nonaktif.
  Future<User> requireActive(String userId) async {
    final user = await _userById(userId);
    if (!user.isActive) throw const AppException('Pengguna ini sudah nonaktif.');
    return user;
  }

  /// Memeriksa ke database, bukan ke data sesi yang bisa sudah basi.
  Future<User> requireOwner(String userId) async {
    final user = await _userById(userId);
    if (!user.isOwner || !user.isActive) {
      throw const AppException('Hanya owner yang boleh melakukan ini.');
    }
    return user;
  }

  Future<(User, String? rejection)> _tryPin(String userId, String pin) async {
    final user = await requireActive(userId);

    final (wrong, lockedUntil) = await _readWrongPins(userId);
    final now = _now();
    if (lockedUntil > now) {
      final seconds = ((lockedUntil - now) / 1000).ceil();
      return (
        user,
        'Terlalu banyak PIN salah. Coba lagi dalam $seconds detik.',
      );
    }

    if (verifyPin(pin, user.pinSalt, user.pinHash)) {
      await _clearWrongPins(userId);
      return (user, null);
    }

    if (wrong + 1 >= maxWrongPins) {
      await _writeWrongPins(userId, 0, now + lockDuration.inMilliseconds);
      await _audit(userId, 'login_locked', userId);
      return (
        user,
        'PIN salah $maxWrongPins kali. '
            'Coba lagi dalam ${lockDuration.inSeconds} detik.',
      );
    }
    await _writeWrongPins(userId, wrong + 1, 0);
    return (user, 'PIN salah.');
  }

  Future<User> _insertUser({
    required String name,
    required String role,
    required String pin,
    String? actorId,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw const AppException('Nama wajib diisi.');
    if (role != roleOwner && role != roleCashier) {
      throw const AppException('Peran tidak dikenal.');
    }
    _checkPin(pin);
    await _checkNameFree(cleanName);

    final id = newId();
    final salt = newPinSalt();
    final now = _now();
    final user = await _db.into(_db.users).insertReturning(UsersCompanion.insert(
          id: id,
          name: cleanName,
          role: role,
          pinHash: hashPin(pin, salt),
          pinSalt: salt,
          createdAt: now,
          updatedAt: now,
        ));
    await _audit(actorId ?? id, 'create_user', id);
    return user;
  }

  void _checkPin(String pin) {
    if (!isValidPin(pin)) throw const AppException('PIN harus 4 sampai 6 angka.');
  }

  Future<void> _checkNameFree(String name, {String? exceptId}) async {
    final users = await (_db.select(_db.users)
          ..where((t) => t.isActive.equals(true)))
        .get();
    final taken = users.any((u) =>
        u.id != exceptId && u.name.toLowerCase() == name.toLowerCase());
    if (taken) throw AppException('Nama "$name" sudah dipakai.');
  }

  Future<User> _userById(String id) async {
    final user = await (_db.select(_db.users)..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (user == null) throw const AppException('Pengguna tidak ditemukan.');
    return user;
  }

  String _lockKey(String userId) => 'pin_lock:$userId';

  Future<(int wrong, int lockedUntil)> _readWrongPins(String userId) async {
    final row = await (_db.select(_db.appSettings)
          ..where((t) => t.key.equals(_lockKey(userId))))
        .getSingleOrNull();
    if (row == null) return (0, 0);
    final parts = row.value.split('|');
    return (int.parse(parts[0]), int.parse(parts[1]));
  }

  Future<void> _writeWrongPins(String userId, int wrong, int lockedUntil) =>
      _db.into(_db.appSettings).insertOnConflictUpdate(
            AppSettingsCompanion.insert(
              key: _lockKey(userId),
              value: '$wrong|$lockedUntil',
            ),
          );

  Future<void> _clearWrongPins(String userId) =>
      (_db.delete(_db.appSettings)..where((t) => t.key.equals(_lockKey(userId))))
          .go();

  Future<void> _audit(String actorId, String action, String userId) =>
      _db.into(_db.auditLog).insert(AuditLogCompanion.insert(
            id: newId(),
            userId: Value(actorId),
            action: action,
            entity: 'users',
            entityId: Value(userId),
            createdAt: _now(),
          ));
}
