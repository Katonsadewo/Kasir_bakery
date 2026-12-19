import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/data/repositories/device_repository.dart';

import 'helpers.dart';

void main() {
  late TestShop shop;

  setUp(() async => shop = await TestShop.open());
  tearDown(() => shop.db.close());

  Future<void> change(
    DeviceRole role, {
    User? actor,
    User? approver,
    String pin = '1234',
  }) =>
      shop.device.changeRole(
        actor: actor ?? shop.owner,
        ownerId: (approver ?? shop.owner).id,
        pin: pin,
        role: role,
      );

  test('berganti, tercatat di audit, dan bisa kembali', () async {
    final roles = expectLater(
        shop.device.watchRole(),
        emitsInOrder(
            [DeviceRole.cashier, DeviceRole.stock, DeviceRole.cashier]));
    await pumpEventQueue();
    await change(DeviceRole.stock, actor: shop.sari);
    await pumpEventQueue();
    final audit = (await shop.audit('change_device_role')).single;
    expect(audit.userId, shop.owner.id);
    expect(jsonDecode(audit.detail!), {
      'actor_id': shop.sari.id,
      'device_id': await shop.settings.deviceId(),
      'from': 'cashier',
      'to': 'stock',
    });
    await change(DeviceRole.cashier);
    await roles;
    await shop.shifts.openShift(user: shop.sari, openingCash: 0);
  });

  test('PIN salah dan PIN kasir ditolak; 5x salah mengunci login', () async {
    await expectLater(
        change(DeviceRole.stock,
            actor: shop.sari, approver: shop.sari, pin: '1111'),
        throwsApp('Hanya owner'));
    for (var i = 0; i < 5; i++) {
      await expectLater(
          change(DeviceRole.stock, pin: '9999'), throwsApp('PIN salah'));
    }
    await expectLater(shop.auth.login(userId: shop.owner.id, pin: '1234'),
        throwsApp('Terlalu banyak'));
    expect(await shop.device.role(), DeviceRole.cashier);
    expect(await shop.audit('change_device_role'), isEmpty);
  });

  test('peran yang sama, shift terbuka, dan keranjang berisi ditolak',
      () async {
    await expectLater(change(DeviceRole.cashier), throwsApp('sudah memakai'));

    final shift = await shop.shifts.openShift(user: shop.sari, openingCash: 0);
    await expectLater(change(DeviceRole.stock), throwsApp('shift terbuka'));
    await shop.shifts
        .closeShift(actor: shop.sari, shiftId: shift.id, countedCash: 0);

    final cart = shop.cart([shop.single('Topping Oreo', 1)]);
    await shop.settings.saveCartDraft(cart);
    await expectLater(change(DeviceRole.stock), throwsApp('belum dibayar'));
    await shop.settings.clearCartDraft();
    await change(DeviceRole.stock);
  });

  test('menunggu keranjang yang masih disimpan', () async {
    await shop.produce({'Topping Oreo': 5});
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(shop.db),
      clockProvider.overrideWithValue(() => shop.now),
    ]);
    addTearDown(container.dispose);
    await container.read(cartProvider.future);
    final flavor = shop.flavors['Topping Oreo']!;
    final adding = container
        .read(cartProvider.notifier)
        .addSingle(shop.productOf('Topping Oreo'), flavor);
    await expectLater(
        container.read(deviceRepositoryProvider).changeRole(
            actor: shop.owner,
            ownerId: shop.owner.id,
            pin: '1234',
            role: DeviceRole.stock),
        throwsApp('belum dibayar'));
    await adding;
  });

  test('perangkat stok: tidak bisa buka shift atau menjual, stok tetap bisa',
      () async {
    await change(DeviceRole.stock);
    await expectLater(shop.shifts.openShift(user: shop.sari, openingCash: 0),
        throwsApp('perangkat stok'));
    await shop.produce({'Topping Oreo': 5});

    // Walau ada shift terbuka, misal dari data yang tidak wajar.
    await shop.forceRole(DeviceRole.cashier);
    await shop.shifts.openShift(user: shop.sari, openingCash: 0);
    await shop.forceRole(DeviceRole.stock);
    await expectLater(shop.sell([shop.single('Topping Oreo', 1)]),
        throwsApp('perangkat stok'));
    expect(await shop.db.select(shop.db.sales).get(), isEmpty);
  });
}
