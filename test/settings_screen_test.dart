import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/data/repositories/device_repository.dart';
import 'package:kasir_donat/features/home/home_screen.dart';
import 'package:kasir_donat/features/settings/settings_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_helpers.dart';

void main() {
  Future<DeviceRole> role(AppTester app) => app.db(() => app.shop.device.role());

  testWidgets('owner mengganti nama toko; kasir tidak melihat menunya',
      (tester) async {
    final app = await AppTester.start(tester, asOwner: true);
    await app.tapText('Pengaturan');
    expect(find.text('Pengguna dan PIN'), findsOneWidget);
    expect(find.text('Toko Donat'), findsOneWidget);
    await app.tapText('Nama toko di struk');
    await app.type(find.byType(TextField), 'Donat Enak');
    await app.tapText('Simpan');
    expect(find.text('Donat Enak'), findsOneWidget);

    await app.switchTo(app.shop.sari);
    await app.tapText('Pengaturan');
    expect(find.text('Sekarang: Perangkat kasir'), findsOneWidget);
    expect(find.textContaining('sinkron belum tersedia'), findsOneWidget);
    expect(find.text('Pengguna dan PIN'), findsNothing);
    expect(find.text('Nama toko di struk'), findsNothing);
    await app.close();
  });

  testWidgets('kasir ke stok dan kembali, dengan PIN owner', (tester) async {
    final app = await AppTester.start(tester, openShift: false);
    expect(find.text('Buka shift'), findsOneWidget);
    await app.tapText('Pengaturan');
    await app.tapText('Jadikan perangkat stok');
    await app.tapText('Batal');
    await app.tapText('Jadikan perangkat stok');
    await app.tapText('Lanjut');
    expect(find.text('Menjadikan perangkat ini perangkat stok.'),
        findsOneWidget);
    await app.typePin('1111');
    expect(find.text('PIN salah.'), findsOneWidget);
    expect(await role(app), DeviceRole.cashier);
    await app.typePin('1234');
    expect(find.byType(SettingsScreen), findsOneWidget);
    expect(find.text('Sekarang: Perangkat stok'), findsOneWidget);
    expect(find.textContaining('sinkron belum tersedia'), findsOneWidget);
    expect(app.container.read(sessionProvider)!.id, app.shop.sari.id);

    await app.back();
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Perangkat stok'), findsOneWidget);
    expect(find.text('Buka shift'), findsNothing);
    expect(find.text('Mulai jualan'), findsNothing);
    expect(find.text('Stok hari ini'), findsOneWidget);

    await app.tapText('Pengaturan');
    await app.tapText('Jadikan perangkat kasir');
    await app.tapText('Lanjut');
    await app.typePin('1234');
    await app.back();
    expect(find.text('Buka shift'), findsOneWidget);
    await app.close();
  });

  testWidgets('shift masih terbuka: tombol ganti peran mati',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Klasik Original': 2});
    await app.tapText('Pengaturan');
    expect(isEnabled(tester, 'Jadikan perangkat stok'), isFalse);
    expect(find.textContaining('Shift Sari masih terbuka'), findsOneWidget);
    await app.close();
  });

  testWidgets('pesanan belum dibayar: tombol ganti peran mati',
      (tester) async {
    final app = await AppTester.start(tester,
        openShift: false,
        stock: {'Klasik Original': 2},
        arrange: (shop) => shop.settings
            .saveCartDraft(shop.cart([shop.single('Klasik Original', 1)])));
    await app.tapText('Pengaturan');
    expect(isEnabled(tester, 'Jadikan perangkat stok'), isFalse);
    expect(find.textContaining('Masih ada pesanan belum dibayar'),
        findsOneWidget);
    await app.close();
  });

  testWidgets('shift terbuka selagi mengetik PIN: ditolak lapisan data',
      (tester) async {
    final app = await AppTester.start(tester, openShift: false);
    await app.tapText('Pengaturan');
    await app.tapText('Jadikan perangkat stok');
    await app.tapText('Lanjut');
    await app.db(() =>
        app.shop.shifts.openShift(user: app.shop.sari, openingCash: 0));
    await app.typePin('1234');
    expect(find.textContaining('Masih ada shift terbuka'), findsOneWidget);
    expect(await role(app), DeviceRole.cashier);
    await app.close();
  });

  testWidgets('peran masih dimuat: tombol jualan belum tampil',
      (tester) async {
    final app = await AppTester.start(tester, overrides: [
      deviceRoleProvider.overrideWith((ref) => Completer<DeviceRole>().future.asStream()),
    ], settle: false);
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Mulai jualan'), findsNothing);
    expect(find.text('Tutup shift'), findsNothing);
    await app.close();
  });

  for (final size in [phone, tablet]) {
    testWidgets('teks besar di $size', (tester) async {
      final app = await AppTester.start(tester,
          openShift: false, asOwner: true, size: size, textScale: 2);
      await app.tapText('Pengaturan');
      await app.tapText('Jadikan perangkat stok');
      await app.tapText('Lanjut');
      await app.typePin('1234');
      expect(find.text('Sekarang: Perangkat stok'), findsOneWidget);
      await app.back();
      expect(find.text('Perangkat stok'), findsOneWidget);
      await app.close();
    });
  }
}
