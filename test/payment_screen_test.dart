import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/domain/cart.dart';
import 'package:kasir_donat/features/auth/login_screen.dart';
import 'package:kasir_donat/features/cashier/cashier_screen.dart';
import 'package:kasir_donat/features/cashier/payment_screen.dart';
import 'package:kasir_donat/features/cashier/receipt_screen.dart';
import 'package:kasir_donat/features/cashier/receipt_text.dart';
import 'package:kasir_donat/features/sales/sale_tile.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_helpers.dart';

void main() {
  testWidgets('tunai: dari ketuk sampai struk, lalu transaksi baru',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Klasik Original': 5});
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    await app.tap(tile('Klasik Original'));
    await app.tapText(pay(12000));

    // Keyboard tidak langsung muncul menutupi tombol pecahan.
    expect(tester.testTextInput.isVisible, isFalse);
    expect(isEnabled(tester, 'Selesai'), isFalse);

    await app.type(find.byType(TextField), '10000');
    expect(find.text('Kurang ${formatRupiah(2000)}'), findsOneWidget);
    expect(isEnabled(tester, 'Selesai'), isFalse);

    await app.tapText(formatRupiah(50000));
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '50.000');
    expect(find.text('Kembalian ${formatRupiah(38000)}'), findsOneWidget);

    await tester.ensureVisible(find.text('Selesai'));
    await tester.tap(find.text('Selesai'));
    // Total tidak pernah tampil Rp 0 selama keranjang diganti baru.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)));
      await tester.pump(const Duration(milliseconds: 5));
      if (find.byType(PaymentScreen).evaluate().isNotEmpty) {
        expect(
            find.descendant(
                of: find.byType(PaymentScreen),
                matching: find.text(formatRupiah(0))),
            findsNothing);
      }
    }
    await app.settle();

    expect(find.byType(ReceiptScreen), findsOneWidget);
    expect(find.byType(PaymentScreen), findsNothing);
    expect(find.text('Toko Donat'), findsOneWidget);
    expect(find.text('Kasir: Sari'), findsOneWidget);
    expect(find.text('19 Des 2026, 12.00 WIB'), findsOneWidget);
    expect(find.text('2x Klasik Original'), findsOneWidget);
    expect(find.text(formatRupiah(38000)), findsOneWidget);
    expect((await app.db(() => app.shop.level('Klasik Original'))).available, 3);

    // Tombol kembali perangkat menuju kasir, bukan ke pembayaran.
    await tester.binding.handlePopRoute();
    await app.settle();
    expect(find.byType(CashierScreen), findsOneWidget);
    expect(find.byType(PaymentScreen), findsNothing);
    expect(isEnabled(tester, pay(0)), isFalse);
    expect(inTile('Klasik Original', 'Sisa 3'), findsOneWidget);
    await app.close();
  });

  testWidgets('QRIS dengan referensi, dan struk dibagikan', (tester) async {
    const channel = MethodChannel('dev.fluttercommunity.plus/share');
    final shared = <String>[];
    var fail = false;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel,
        (call) async {
      if (fail) throw PlatformException(code: 'gagal');
      shared.add((call.arguments as Map)['text'] as String);
      return 'ok';
    });
    final app = await AppTester.start(tester, stock: {'Klasik Original': 5});
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    await app.tapText('Lihat pesanan');
    await app.tap(find.text(pay(6000)).last);
    await app.tapText('QRIS');
    await app.type(find.byType(TextField), 'AB12');
    await app.tapText('Sudah dibayar');

    expect(find.text('Referensi: AB12'), findsOneWidget);
    expect(find.text('Kembalian'), findsNothing);
    await app.tapText('Bagikan ke WhatsApp');
    expect(shared.single, contains('Bayar: QRIS'));
    fail = true;
    await app.tapText('Bagikan ke WhatsApp');
    expect(find.textContaining('Struk gagal dibagikan'), findsOneWidget);

    await app.tapText('Transaksi baru');
    expect(find.byType(CashierScreen), findsOneWidget);
    await app.close();
  });

  testWidgets('pecahan dan tombol Selesai terjangkau saat keyboard terbuka',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Klasik Original': 5});
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    await app.tapText(pay(6000));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await app.type(find.byType(TextField), '7000');
    expect(tester.getBottomLeft(find.text('Selesai')).dy,
        lessThan(phone.height - 300));
    await app.tapText(formatRupiah(10000));
    expect(find.text('Kembalian ${formatRupiah(4000)}'), findsOneWidget);
    await app.close();
  });

  testWidgets('gagal menyimpan: pesan tampil dan keranjang utuh',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Klasik Original': 1});
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    await app.tapText(pay(6000));
    await app.db(() => app.shop.produce({'Klasik Original': -1}));
    await app.settle();
    await app.tapText('Uang pas');
    await app.tapText('Selesai');
    expect(find.text('Stok Klasik Original tinggal 0.'), findsOneWidget);
    expect(find.byType(PaymentScreen), findsOneWidget);
    expect(isEnabled(tester, 'Selesai'), isTrue);
    expect(app.cart.pieces, 1);
    await app.close();
  });

  testWidgets('terkunci saat menyimpan: layar login utuh, transaksi di riwayat',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Klasik Original': 5});
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    await app.tapText(pay(6000));
    await app.tapText('Uang pas');
    await app.tapAndLock(find.text('Selesai'));
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(ReceiptScreen), findsNothing);

    app.container.read(sessionProvider.notifier).start(app.shop.sari);
    await app.settle();
    expect(app.cart.isEmpty, isTrue);
    await app.tapText('Riwayat hari ini');
    expect(find.byType(SaleTile), findsOneWidget);
    await app.close();
  });

  testWidgets('teks struk lengkap', (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Klasik Original': 5, 'Klasik Gula halus': 5});
    final text = await app.db(() async {
      final shop = app.shop;
      final id = await shop.sales.checkout(
        cashier: shop.sari,
        cart: shop.cart([
          shop.single('Klasik Original', 2),
          shop.bundle('Paket 3 Klasik',
              {'Klasik Original': 1, 'Klasik Gula halus': 2}),
        ]).withNote('Dibungkus'),
        payment: const PaymentInput.cash(30000),
      );
      return receiptText(await shop.sales.receiptOf(id, viewer: shop.sari));
    });
    expect(
      text.replaceAll('\u00a0', ' ').replaceFirst(RegExp('No. .*'), 'No. X'),
      '*Toko Donat*\n'
      'No. X\n'
      '19 Des 2026, 12.00 WIB\n'
      'Kasir: Sari\n'
      '\n'
      '2x Klasik Original = Rp 12.000\n'
      '1x Paket 3 Klasik = Rp 16.000\n'
      '   1x Klasik Original\n'
      '   2x Klasik Gula halus\n'
      '\n'
      'Catatan: Dibungkus\n'
      '\n'
      '*Total: Rp 28.000*\n'
      'Bayar: Tunai\n'
      'Uang diterima: Rp 30.000\n'
      'Kembalian: Rp 2.000\n'
      '\n'
      'Terima kasih!',
    );
    await app.close();
  });
}
