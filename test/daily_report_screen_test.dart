import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/core/time.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/data/repositories/device_repository.dart';
import 'package:kasir_donat/domain/cart.dart';
import 'package:kasir_donat/features/reports/daily_report_screen.dart';
import 'package:kasir_donat/features/sales/sale_detail_screen.dart';
import 'package:kasir_donat/features/shifts/shift_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'widget_helpers.dart';

void main() {
  const stock = {'Donat': 20, 'Bomboloni': 4};

  /// Dijual 58.000 (tunai 40.000, QRIS 18.000), void 6.000, shift ditutup.
  Future<void> fullDay(TestShop shop) async {
    await shop.sell([
      shop.bundle(
          'Paket Mix Donat', {'Klasik Original': 3, 'Topping Oreo': 3}),
    ], payment: const PaymentInput.cash(50000));
    await shop.sell([shop.single('Topping Oreo', 2)]);
    await shop
        .voidSale(await shop.sell([shop.single('Klasik Original', 1)]));
    final shift = await shop.db.select(shop.db.shifts).getSingle();
    await shop.shifts.closeShift(
        actor: shop.sari,
        shiftId: shift.id,
        countedCash: 140000,
        leftovers: shop.counts({'Donat': 11, 'Bomboloni': 5}));
  }

  Future<void> openReport(AppTester app) async {
    await app.tapText('Laporan harian');
    expect(find.byType(DailyReportScreen), findsOneWidget);
  }

  Finder row(String label, String value) => find.byWidgetPredicate(
      (w) => w is AmountRow && w.label == label && w.value == value);

  test('tanggal bisnis maju, mundur, dan lewat bulan', () {
    expect(addDays('2026-12-19', 1), '2026-12-20');
    expect(addDays('2026-03-01', -1), '2026-02-28');
    expect(addDays('2026-12-31', 1), '2027-01-01');
  });

  testWidgets('angka utama, stok, dan void terpisah', (tester) async {
    final app = await AppTester.start(tester,
        stock: stock, arrange: fullDay, asOwner: true);
    await openReport(app);
    expect(find.text('Hari ini, Sabtu, 19 Des 2026'), findsOneWidget);
    expect(row('Total', formatRupiah(58000)), findsOneWidget);
    expect(row('Transaksi', '2'), findsOneWidget);
    expect(row('Tunai (1 transaksi)', formatRupiah(40000)), findsOneWidget);
    expect(row('QRIS (1 transaksi)', formatRupiah(18000)), findsOneWidget);
    expect(row('Sari (2 transaksi)', formatRupiah(58000)), findsOneWidget);
    expect(row('2x Donat Topping', formatRupiah(18000)), findsOneWidget);
    expect(row('1x Paket Mix Donat', formatRupiah(40000)), findsOneWidget);
    expect(row('Topping Oreo', '5 pcs'), findsOneWidget);
    expect(row('Klasik Original', '3 pcs'), findsOneWidget);
    // Donat, lalu Bomboloni.
    for (final line in [
      'Sisa akhir 11',
      'Sisa kemarin 0 · Produksi 20 · Terjual 8 · Dibuang 0',
      'Sisa menurut aplikasi 12 · Dihitung 11',
      'Selisih: Kurang 1',
      'Sisa akhir 5',
      'Sisa kemarin 0 · Produksi 4 · Terjual 0 · Dibuang 0',
      'Sisa menurut aplikasi 4 · Dihitung 5',
      'Selisih: Lebih 1',
    ]) {
      expect(find.text(line), findsOneWidget, reason: line);
    }
    expect(find.textContaining('belum final'), findsNothing);

    expect(find.textContaining('Tidak masuk total'), findsOneWidget);
    expect(row('1 transaksi', formatRupiah(6000)), findsOneWidget);
    await app.tapText('DIBATALKAN');
    expect(find.byType(SaleDetailScreen), findsOneWidget);
    expect(find.text('Alasan: Salah input'), findsOneWidget);
    expect(find.textContaining('Kembalikan uang tunai'), findsNothing);
    await app.close();
  });

  testWidgets('pindah tanggal: angka lama tidak tersisa, hari kosong berpesan',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: stock, arrange: fullDay, asOwner: true);
    await openReport(app);
    expect(tooltipEnabled(tester, 'Hari berikutnya'), isFalse);

    await tester.tap(find.byTooltip('Hari sebelumnya'));
    await tester.pump();
    expect(find.text('Jumat, 18 Des 2026'), findsOneWidget);
    expect(find.byType(AmountRow), findsNothing);
    await app.settle();
    expect(find.textContaining('Belum ada penjualan atau stok'),
        findsOneWidget);

    await app.tap(find.byTooltip('Hari berikutnya'));
    expect(row('Total', formatRupiah(58000)), findsOneWidget);
    expect(tooltipEnabled(tester, 'Hari berikutnya'), isFalse);

    // Pemilih tanggal tidak menerima besok.
    await app.tapText('Hari ini, Sabtu, 19 Des 2026');
    // Angka 20 juga ada di bagian stok.
    await app.tap(find.descendant(
        of: find.byType(Dialog), matching: find.text('20')));
    await app.tapText('OKE');
    expect(find.text('Hari ini, Sabtu, 19 Des 2026'), findsOneWidget);
    await app.tapText('Hari ini, Sabtu, 19 Des 2026');
    await app.tap(find.text('17'));
    await app.tapText('OKE');
    expect(find.text('Kamis, 17 Des 2026'), findsOneWidget);
    await app.close();
  });

  testWidgets('lewat tengah malam: tanggal tetap, hari berikutnya terbuka',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: stock, arrange: fullDay, asOwner: true);
    await openReport(app);
    app.shop.now = wib(20, 0, 1);
    app.container.invalidate(businessDateProvider);
    await app.settle();
    expect(find.text('Sabtu, 19 Des 2026'), findsOneWidget);
    expect(row('Total', formatRupiah(58000)), findsOneWidget);
    await app.tap(find.byTooltip('Hari berikutnya'));
    expect(find.text('Hari ini, Minggu, 20 Des 2026'), findsOneWidget);
    await app.close();
  });

  testWidgets('shift terbuka: keterangan dan sisa belum dihitung',
      (tester) async {
    final app = await AppTester.start(tester, stock: stock, asOwner: true);
    await openReport(app);
    expect(find.textContaining('belum final'), findsOneWidget);
    expect(find.textContaining('Belum dihitung'), findsNWidgets(2));
    expect(find.textContaining('Selisih:'), findsNothing);
    expect(find.textContaining('hanya berisi data dari perangkat ini'),
        findsNothing);
    await app.close();
  });

  testWidgets('sisa kemarin, dibuang, dan menu lain di hari berikutnya',
      (tester) async {
    final app = await AppTester.start(tester, asOwner: true, stock: stock,
        arrange: (shop) async {
      await shop.addSaltbread(stock: 6);
      shop.now = wib(20, 9);
      await shop.discard({'Donat': 3, 'Saltbread Original': 1});
    });
    await openReport(app);
    expect(find.text('Sisa kemarin 20 · Produksi 0 · Terjual 0 · Dibuang 3'),
        findsOneWidget);
    expect(find.text('Sisa akhir 17'), findsOneWidget);
    expect(find.text('Saltbread Original'), findsOneWidget);
    expect(find.text('Sisa kemarin 6 · Produksi 0 · Terjual 0 · Dibuang 1'),
        findsOneWidget);
    await app.close();
  });

  testWidgets('tanggal dari sebelum stok terbawa: "-", bukan 0',
      (tester) async {
    final app = await AppTester.start(tester, asOwner: true, stock: stock,
        arrange: (shop) async {
      shop.now = wib(20, 9);
      // Seperti hasil migrasi: stok baru terbawa mulai tanggal 20.
      await shop.db.update(shop.db.stockItems).write(
          const StockItemsCompanion(carryFrom: Value('2026-12-20')));
    });
    await openReport(app);
    await app.tap(find.byTooltip('Hari sebelumnya'));
    expect(find.text('Sisa kemarin - · Produksi 20 · Terjual 0 · Dibuang 0'),
        findsOneWidget);
    expect(find.text('Sisa akhir -'), findsNWidgets(2));
    expect(find.textContaining('sebelum stok terbawa'), findsOneWidget);
    await app.close();
  });

  testWidgets('perangkat stok: peringatan data perangkat ini saja',
      (tester) async {
    final app = await AppTester.start(tester,
        openShift: false,
        stock: stock,
        asOwner: true,
        arrange: (shop) => shop.forceRole(DeviceRole.stock));
    await openReport(app);
    expect(find.textContaining('hanya berisi data dari perangkat ini'),
        findsOneWidget);
    await app.close();
  });

  testWidgets('kasir tidak melihat menu maupun angka laporan', (tester) async {
    final app = await AppTester.start(tester,
        stock: stock, arrange: fullDay, asOwner: true);
    await openReport(app);

    // Sesi berganti tanpa layar laporan ditutup dulu.
    app.container.read(sessionProvider.notifier).start(app.shop.sari);
    await tester.pump();
    expect(find.byType(AmountRow), findsNothing);
    await app.settle();
    expect(find.byType(AmountRow), findsNothing);
    expect(find.text('Laporan hanya untuk owner.'), findsOneWidget);

    app.container.read(sessionProvider.notifier).start(app.shop.owner);
    await app.settle();
    app.container.read(sessionProvider.notifier).lock();
    await tester.pump();
    expect(find.byType(AmountRow), findsNothing);
    await app.switchTo(app.shop.sari);
    expect(find.text('Laporan harian'), findsNothing);
    await app.close();
  });

  for (final size in [phone, tablet]) {
    testWidgets('teks besar di $size', (tester) async {
      final app = await AppTester.start(tester,
          stock: stock,
          arrange: fullDay,
          asOwner: true,
          size: size,
          textScale: 2);
      await openReport(app);
      await tester.ensureVisible(find.text('Selisih: Lebih 1'));
      await tester.pumpAndSettle();
      await app.tapText('DIBATALKAN');
      expect(find.byType(SaleDetailScreen), findsOneWidget);
      await app.close();
    });
  }
}
