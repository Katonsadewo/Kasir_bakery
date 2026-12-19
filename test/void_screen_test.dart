import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/core/widgets/pin_pad.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/data/repositories/auth_repository.dart';
import 'package:kasir_donat/data/repositories/device_repository.dart';
import 'package:kasir_donat/domain/cart.dart';
import 'package:kasir_donat/features/auth/login_screen.dart';
import 'package:kasir_donat/features/auth/owner_approval_screen.dart';
import 'package:kasir_donat/features/sales/sale_detail_screen.dart';
import 'package:kasir_donat/features/sales/void_sale_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'widget_helpers.dart';

void main() {
  const stock = {'Klasik Original': 10, 'Topping Oreo': 10};

  /// Sari menjual 2 Klasik Original, tunai Rp 12.000.
  Future<void> sellCash(TestShop shop) => shop.sell(
      [shop.single('Klasik Original', 2)],
      payment: const PaymentInput.cash(20000));

  Future<Sale> sale(AppTester app) =>
      app.db(() => app.shop.db.select(app.shop.db.sales).getSingle());

  /// Dari beranda ke detail transaksi pertama di riwayat.
  Future<void> openDetail(AppTester app) async {
    await app.tapText('Riwayat hari ini');
    await app.tap(find.textContaining('-20261219-').first);
    expect(find.byType(SaleDetailScreen), findsOneWidget);
  }

  /// Dari detail ke PIN owner, dengan alasan pilihan cepat.
  Future<void> openApproval(AppTester app) async {
    await app.tapText('Batalkan transaksi');
    await app.tapText('Salah input');
    await app.tapText('Lanjut ke PIN owner');
    expect(find.byType(OwnerApprovalScreen), findsOneWidget);
  }

  group('riwayat', () {
    Future<void> twoShifts(TestShop shop) async {
      await sellCash(shop);
      final shift = await shop.db.select(shop.db.shifts).getSingle();
      await shop.shifts.closeShift(
          actor: shop.sari,
          shiftId: shift.id,
          countedCash: 112000,
          leftovers:
              shop.counts({'Klasik Original': 8, 'Topping Oreo': 10}));
      final budi = await shop.addCashier('Budi', '2222');
      await shop.shifts.openShift(user: budi, openingCash: 0);
      shop.now = wib(19, 13, 5);
      await shop.sell([shop.single('Topping Oreo', 1)], cashier: budi);
    }

    testWidgets('kasir hanya shift miliknya, owner semua', (tester) async {
      final app =
          await AppTester.start(tester, stock: stock, arrange: twoShifts);
      await app.tapText('Riwayat hari ini');
      expect(find.text('12.00 · Tunai · Selesai'), findsOneWidget);
      expect(find.textContaining('QRIS'), findsNothing);

      // Shiftnya sudah ditutup: tidak bisa dibatalkan, alasannya tampil.
      await app.tap(find.text('12.00 · Tunai · Selesai'));
      expect(find.text('Batalkan transaksi'), findsNothing);
      expect(find.textContaining('sudah ditutup'), findsOneWidget);

      await app.switchTo(app.shop.owner);
      await app.tapText('Riwayat hari ini');
      expect(find.text('13.05 · Budi · QRIS · Selesai'), findsOneWidget);
      expect(find.text('12.00 · Sari · Tunai · Selesai'), findsOneWidget);
      await app.close();
    });

    testWidgets('kosong', (tester) async {
      final app = await AppTester.start(tester);
      await app.tapText('Riwayat hari ini');
      expect(find.textContaining('Belum ada transaksi'), findsOneWidget);
      await app.close();
    });

    testWidgets('shift lewat tengah malam: tanggal kemarin ditulis',
        (tester) async {
      final app = await AppTester.start(tester, stock: stock,
          arrange: (shop) async {
        await sellCash(shop);
        shop.now = wib(20, 1);
      });
      await app.tapText('Riwayat hari ini');
      expect(find.text('19 Des 2026, 12.00 · Tunai · Selesai'), findsOneWidget);
      await app.close();
    });
  });

  testWidgets('PIN salah lalu benar: DIBATALKAN di detail, riwayat, WhatsApp',
      (tester) async {
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    final shared = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      shared.add((call.arguments as Map)['text'] as String);
      return 'ok';
    });
    final app = await AppTester.start(tester, stock: stock, arrange: sellCash);
    final receiptNo = (await sale(app)).receiptNo;
    await openDetail(app);

    await app.tapText('Batalkan transaksi');
    expect(isEnabled(tester, 'Lanjut ke PIN owner'), isFalse);
    await app.type(find.byType(TextField), '   ');
    expect(isEnabled(tester, 'Lanjut ke PIN owner'), isFalse);
    await app.type(find.byType(TextField), 'Donat jatuh');
    await app.tapText('Lanjut ke PIN owner');
    expect(find.text('PIN owner: Katon'), findsOneWidget);
    expect(
        find.text('Membatalkan transaksi $receiptNo, '
            'total ${formatRupiah(12000)}. Alasan: Donat jatuh'),
        findsOneWidget);

    await app.typePin('9999');
    expect(find.text('PIN salah.'), findsOneWidget);
    expect((await sale(app)).status, 'completed');

    // Alasan masih ada setelah kembali.
    await app.back();
    expect(find.text('Donat jatuh'), findsOneWidget);
    await app.tapText('Lanjut ke PIN owner');
    app.shop.now = wib(19, 13);
    await app.typePin('1234');

    expect(find.byType(SaleDetailScreen), findsOneWidget);
    expect(find.byType(VoidSaleScreen), findsNothing);
    expect(find.text('DIBATALKAN'), findsOneWidget);
    expect(find.text('Alasan: Donat jatuh'), findsOneWidget);
    expect(find.text('Dibatalkan: 19 Des 2026, 13.00 WIB'), findsOneWidget);
    expect(find.text('Disetujui: Katon'), findsOneWidget);
    expect(find.text('Batalkan transaksi'), findsNothing);
    expect(
        find.text('Kembalikan uang tunai ${formatRupiah(12000)} ke pembeli.'),
        findsOneWidget);
    expect(app.container.read(sessionProvider)!.id, app.shop.sari.id);
    expect((await app.db(() => app.shop.level('Klasik Original'))).available,
        10);

    await app.tapText('Bagikan ke WhatsApp');
    expect(
        shared.single,
        contains('*DIBATALKAN*\n'
            'Alasan: Donat jatuh\n'
            'Dibatalkan: 19 Des 2026, 13.00 WIB\n'
            'Disetujui: Katon\n'));
    expect(shared.single, isNot(contains('Terima kasih')));

    await app.back();
    expect(find.text('DIBATALKAN'), findsOneWidget);
    expect(
        tester
            .widget<Text>(find.text(formatRupiah(12000)))
            .style!
            .decoration,
        TextDecoration.lineThrough);
    await app.close();
  });

  testWidgets('PIN salah 5 kali: terkunci, PIN benar pun ditolak',
      (tester) async {
    final app = await AppTester.start(tester, stock: stock, arrange: sellCash);
    await openDetail(app);
    await openApproval(app);
    for (var i = 0; i < 5; i++) {
      await app.typePin('9999');
    }
    expect(find.textContaining('PIN salah 5 kali'), findsOneWidget);
    await app.typePin('1234');
    expect(find.textContaining('Terlalu banyak PIN salah'), findsOneWidget);
    expect((await sale(app)).status, 'completed');

    app.shop.now += 31000;
    await app.typePin('1234');
    expect(find.text('DIBATALKAN'), findsOneWidget);
    await app.close();
  });

  testWidgets('OK diketuk dua kali hanya dihitung sekali', (tester) async {
    final app = await AppTester.start(tester, stock: stock, arrange: sellCash);
    await openDetail(app);
    await openApproval(app);
    for (final digit in ['1', '2', '3', '4']) {
      await app.tap(find.widgetWithText(FilledButton, digit));
    }
    await tester.ensureVisible(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.tap(find.text('OK'));
    await app.settle();
    expect(find.byType(SaleDetailScreen), findsOneWidget);
    expect(find.text('DIBATALKAN'), findsOneWidget);
    expect(await app.db(() => app.shop.audit('void_sale')), hasLength(1));
    await app.close();
  });

  testWidgets('owner lebih dari satu: pilih dulu', (tester) async {
    final app = await AppTester.start(tester, stock: stock,
        arrange: (shop) async {
      await sellCash(shop);
      await shop.auth.addUser(
          actor: shop.owner, name: 'Rina', role: roleOwner, pin: '5678');
    });
    await openDetail(app);
    await openApproval(app);
    expect(find.byType(PinPad), findsNothing);
    expect(find.text('Sari'), findsNothing);
    await app.tapText('Rina');
    await app.typePin('1234');
    expect(find.text('PIN salah.'), findsOneWidget);
    await app.typePin('5678');
    expect(find.text('Disetujui: Rina'), findsOneWidget);
    await app.close();
  });

  testWidgets('terkunci saat mengetik PIN dan saat void berjalan',
      (tester) async {
    final app = await AppTester.start(tester, stock: stock, arrange: sellCash);
    await openDetail(app);
    await openApproval(app);
    await app.lock();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(OwnerApprovalScreen), findsNothing);

    await app.switchTo(app.shop.sari);
    await openDetail(app);
    await openApproval(app);
    for (final digit in ['1', '2', '3', '4']) {
      await app.tap(find.widgetWithText(FilledButton, digit));
    }
    await tester.ensureVisible(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await app.lock();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await app.close();
  });

  testWidgets('perangkat stok: tidak ada tombol batalkan', (tester) async {
    final app = await AppTester.start(tester, stock: stock,
        arrange: (shop) async {
      await sellCash(shop);
      await shop.forceRole(DeviceRole.stock);
    });
    await openDetail(app);
    expect(find.text('Batalkan transaksi'), findsNothing);
    expect(find.textContaining('hanya bisa dilakukan di perangkat kasir'),
        findsOneWidget);
    await app.close();
  });

  for (final size in [phone, tablet]) {
    testWidgets('teks besar: riwayat sampai batal di $size', (tester) async {
      final app = await AppTester.start(tester,
          stock: stock, arrange: sellCash, size: size, textScale: 2);
      await openDetail(app);
      await openApproval(app);
      await app.typePin('9999');
      await app.typePin('1234');
      expect(find.text('DIBATALKAN'), findsOneWidget);
      await app.back();
      expect(find.text('DIBATALKAN'), findsOneWidget);
      await app.close();
    });
  }
}

