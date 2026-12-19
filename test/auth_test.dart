import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/app_exception.dart';
import 'package:kasir_donat/core/pin_hasher.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/repositories/auth_repository.dart';
import 'package:kasir_donat/data/repositories/shift_repository.dart';

void main() {
  late AppDatabase db;
  late AuthRepository auth;
  late int now;

  setUp(() {
    now = 1797652800000;
    db = AppDatabase(NativeDatabase.memory());
    auth = AuthRepository(db, clock: () => now);
  });
  tearDown(() => db.close());

  Future<User> owner() => auth.createFirstOwner(name: 'Katon', pin: '1234');

  test('hash PIN cocok dengan vektor uji PBKDF2-HMAC-SHA256', () {
    // password="password", salt="salt", 1 putaran.
    expect(hashPin('password', 'c2FsdA==', iterations: 1),
        '1:Eg+2z/z4syxD5yJSVsT4N6hlSMkszDVICAWYfLcL4Xs=');
  });

  test('PIN harus 4 sampai 6 angka', () {
    expect(isValidPin('123'), isFalse);
    expect(isValidPin('1234'), isTrue);
    expect(isValidPin('123456'), isTrue);
    expect(isValidPin('1234567'), isFalse);
    expect(isValidPin('12a4'), isFalse);
  });

  test('PIN tidak disimpan mentah dan salt tiap pengguna berbeda', () async {
    final a = await owner();
    final b = await auth.addUser(
        actor: a, name: 'Sari', role: roleCashier, pin: '1234');
    expect(a.pinHash, isNot(contains('1234')));
    expect(a.pinSalt, isNot(b.pinSalt));
    expect(a.pinHash, isNot(b.pinHash));
  });

  test('owner pertama hanya bisa dibuat sekali', () async {
    await owner();
    await expectLater(owner(), throwsA(isA<AppException>()));
  });

  test('login benar dan salah', () async {
    final a = await owner();
    expect((await auth.login(userId: a.id, pin: '1234')).id, a.id);
    await expectLater(
        auth.login(userId: a.id, pin: '9999'), throwsA(isA<AppException>()));
  });

  test('5 kali salah mengunci 30 detik, lalu bisa login lagi', () async {
    final a = await owner();
    for (var i = 0; i < 5; i++) {
      await expectLater(
          auth.login(userId: a.id, pin: '9999'), throwsA(isA<AppException>()));
    }
    // PIN benar pun ditolak selama terkunci.
    await expectLater(
        auth.login(userId: a.id, pin: '1234'), throwsA(isA<AppException>()));
    now += 30000;
    expect((await auth.login(userId: a.id, pin: '1234')).id, a.id);
  });

  test('kasir tidak bisa menambah pengguna atau mengganti PIN orang lain', () async {
    final a = await owner();
    final sari = await auth.addUser(
        actor: a, name: 'Sari', role: roleCashier, pin: '1111');
    await expectLater(
        auth.addUser(actor: sari, name: 'Budi', role: roleCashier, pin: '2222'),
        throwsA(isA<AppException>()));
    await expectLater(auth.changePin(actor: sari, userId: a.id, pin: '2222'),
        throwsA(isA<AppException>()));
  });

  test('ganti PIN: PIN lama tidak berlaku lagi', () async {
    final a = await owner();
    await auth.changePin(actor: a, userId: a.id, pin: '567890');
    await expectLater(
        auth.login(userId: a.id, pin: '1234'), throwsA(isA<AppException>()));
    expect((await auth.login(userId: a.id, pin: '567890')).id, a.id);
  });

  test('nama aktif tidak boleh kembar', () async {
    final a = await owner();
    await expectLater(
        auth.addUser(actor: a, name: ' katon ', role: roleCashier, pin: '1111'),
        throwsA(isA<AppException>()));
  });

  test('nonaktif: tidak bisa login, dan ditolak bila shift masih terbuka', () async {
    final a = await owner();
    final sari = await auth.addUser(
        actor: a, name: 'Sari', role: roleCashier, pin: '1111');
    final shifts = ShiftRepository(db, clock: () => now);
    final shift = await shifts.openShift(user: sari, openingCash: 0);
    await expectLater(auth.setActive(actor: a, userId: sari.id, active: false),
        throwsA(isA<AppException>()));

    await shifts.closeShift(actor: sari, shiftId: shift.id, countedCash: 0);
    await auth.setActive(actor: a, userId: sari.id, active: false);
    await expectLater(
        auth.login(userId: sari.id, pin: '1111'), throwsA(isA<AppException>()));
    await expectLater(auth.setActive(actor: a, userId: a.id, active: false),
        throwsA(isA<AppException>()));
  });
}
