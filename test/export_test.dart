import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:excel_community/excel_community.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kasir_donat/core/ids.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/export/export_text.dart';
import 'package:kasir_donat/data/export/report_excel.dart';
import 'package:kasir_donat/data/export/report_export_service.dart';
import 'package:kasir_donat/data/export/report_file_output.dart';
import 'package:kasir_donat/data/export/report_pdf.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/data/repositories/report_repository.dart';
import 'package:kasir_donat/domain/cart.dart';
import 'package:kasir_donat/domain/report_period.dart';

import 'helpers.dart';

/// Pengganti dialog Android: mencatat berkas, atau pura-pura dibatalkan.
class FakeOutput implements ReportFileOutput {
  bool cancel = false;
  final saved = <ReportFile>[];
  final shared = <ReportFile>[];

  @override
  Future<bool> save(ReportFile file) async {
    if (!cancel) saved.add(file);
    return !cancel;
  }

  @override
  Future<bool> share(ReportFile file) async {
    if (!cancel) shared.add(file);
    return !cancel;
  }
}

/// Satu lembar Excel yang sudah dibaca balik.
class SheetReader {
  SheetReader(Uint8List bytes, String name)
      : sheet = Excel.decodeBytes(bytes).tables[name]!;

  final Sheet sheet;

  late final List<String> titles = [
    for (final cell in sheet.row(0)) '${cell?.value ?? ''}',
  ];

  List<CellValue?> column(String title) {
    final index = titles.indexOf(title);
    expect(index, isNot(-1), reason: 'kolom $title');
    return [
      for (var r = 1; r < sheet.maxRows; r++)
        index < sheet.row(r).length ? sheet.row(r)[index]?.value : null,
    ];
  }

  List<String?> texts(String title) =>
      [for (final v in column(title)) v?.toString()];

  /// Null = sel kosong; selain angka membuat tes gagal.
  List<int?> numbers(String title) =>
      [for (final v in column(title)) (v as IntCellValue?)?.value];

  /// Seperti SUM satu kolom penuh di Excel.
  int sum(String title) =>
      numbers(title).fold(0, (total, value) => total + (value ?? 0));

  /// Nilai di sebelah [label], untuk lembar Ringkasan.
  CellValue? valueOf(String label) =>
      column('Nilai')[texts(titles.first).indexOf(label)];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestShop shop;
  late AppDatabase db;
  late FakeOutput output;
  late ReportExportService service;

  setUpAll(() => initializeDateFormatting('id_ID'));
  setUp(() async {
    shop = await TestShop.open();
    db = shop.db;
    output = FakeOutput();
    service = ReportExportService(shop.reports, output);
  });
  tearDown(() => db.close());

  final december = ReportPeriod('2026-12-01', '2026-12-31');

  Future<PeriodReport> periodReport(ReportPeriod period) =>
      shop.reports.period(actor: shop.owner, period: period);

  Future<ReportFonts> fonts() async => (
        regular: await File('assets/fonts/Roboto-Regular.ttf').readAsBytes(),
        bold: await File('assets/fonts/Roboto-Bold.ttf').readAsBytes(),
      );

  int pagesOf(Uint8List pdf) =>
      RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(pdf)).length;

  /// 18 Des 20.00 - 20 Des: dua shift, dua kasir, tunai, QRIS, paket, void,
  /// dan satu shift yang lewat tengah malam lalu dibiarkan terbuka.
  Future<void> busyDays() async {
    final budi = await shop.addCashier('Budi', '2222');
    shop.now = wib(18, 20);
    final first =
        await shop.shifts.openShift(user: shop.sari, openingCash: 50000);
    await shop.produce({'Donat': 20, 'Bomboloni': 5});
    await shop.sell([
      shop.single('Topping Oreo', 2),
      shop.bundle(
          'Paket Mix Donat', {'Klasik Original': 3, 'Topping Oreo': 3}),
    ], payment: const PaymentInput.cash(100000)); // 58.000
    shop.now = wib(19, 0, 5);
    await shop.shifts.closeShift(
        actor: shop.sari,
        shiftId: first.id,
        countedCash: 107000,
        leftovers: shop.counts({'Donat': 11, 'Bomboloni': 5}));
    shop.now = wib(19, 20);
    await shop.shifts.openShift(user: budi, openingCash: 0);
    await shop.produce({'Donat': 20});
    final id = await shop.sell([
      shop.bundle('Paket Mix Donat', {'Klasik Original': 3, 'Topping Keju': 3}),
      shop.single('Topping Keju', 1),
    ], cashier: budi, payment: const PaymentInput.cash(49000));
    await shop.voidSale(id, actor: budi);
    await shop.sell([shop.single('Klasik Original', 2)], cashier: budi);
    shop.now = wib(20, 0, 30);
    await shop.produce({'Donat': 5});
    await shop.sell([shop.single('Topping Keju', 1)], cashier: budi);
  }

  group('periode', () {
    test('pilihan cepat, termasuk lewat bulan dan tahun', () {
      expect(ReportPeriod.today('2026-12-19'),
          ReportPeriod('2026-12-19', '2026-12-19'));
      expect(ReportPeriod.last7Days('2026-12-19'),
          ReportPeriod('2026-12-13', '2026-12-19'));
      expect(ReportPeriod.last7Days('2027-01-03'),
          ReportPeriod('2026-12-28', '2027-01-03'));
      expect(ReportPeriod.thisMonth('2028-02-29'),
          ReportPeriod('2028-02-01', '2028-02-29'));
      expect(ReportPeriod.thisMonth('2027-01-01'),
          ReportPeriod('2027-01-01', '2027-01-01'));
      expect(december.dates, hasLength(31));
      expect(ReportPeriod('2026-12-31', '2027-01-01').dates,
          ['2026-12-31', '2027-01-01']);
    });

    test('rentang terbalik atau tanggal tidak sah ditolak', () {
      expect(() => ReportPeriod('2026-12-20', '2026-12-19'),
          throwsApp('Tanggal mulai'));
      for (final bad in ['2026-02-31', '2026-13-01', '19-12-2026', '']) {
        expect(() => ReportPeriod(bad, '2027-01-01'), throwsApp('tidak valid'));
      }
    });

    test('nama berkas', () {
      final period = ReportPeriod('2026-12-01', '2026-12-19');
      expect(reportFileName(period, ExportFormat.xlsx),
          'laporan_2026-12-01_2026-12-19.xlsx');
      expect(reportFileName(period, ExportFormat.pdf),
          'laporan_2026-12-01_2026-12-19.pdf');
    });
  });

  group('laporan periode', () {
    test('= jumlah laporan harian', () async {
      await busyDays();
      final all = await periodReport(december);
      expect((all.total, all.saleCount), (79000, 3));
      expect((all.voidedTotal, all.voidedCount), (49000, 1));
      final days = [
        for (final date in december.dates)
          await shop.reports.daily(actor: shop.owner, businessDate: date),
      ];
      int sum(int Function(PeriodReport) pick) =>
          days.fold(0, (total, day) => total + pick(day));
      expect(sum((d) => d.total), all.total);
      expect(sum((d) => d.saleCount), all.saleCount);
      expect(sum((d) => d.voidedTotal), all.voidedTotal);
      for (final method in ['cash', 'qris']) {
        expect(sum((d) => d.methodTotal(method)), all.methodTotal(method));
      }
      expect(all.days.map((d) => d.total), days.map((d) => d.total));
      expect(all.days.map((d) => d.count), days.map((d) => d.saleCount));
      for (final product in all.products) {
        expect(
            sum((d) => d.products
                .where((p) => p.productId == product.productId)
                .fold(0, (t, p) => t + p.total)),
            product.total);
      }
      (String, String, int, int, int?) row(StockReport s) => (
            s.businessDate,
            s.name,
            s.level.produced,
            s.level.sold,
            s.counted
          );
      expect(all.stock.map(row), days.expand((d) => d.stock).map(row));
    });

    test('batas tanggal memakai WIB, juga di pergantian tahun', () async {
      int at(int year, int month, int day, int hour, int minute) =>
          DateTime.utc(year, month, day, hour - 7, minute)
              .millisecondsSinceEpoch;
      shop.now = at(2026, 12, 31, 23, 59);
      await shop.shifts.openShift(user: shop.sari, openingCash: 0);
      await shop.produce({'Donat': 5});
      await shop.sell([shop.single('Topping Oreo', 1)]);
      shop.now = at(2027, 1, 1, 0, 0);
      await shop.produce({'Donat': 5});
      await shop.sell([shop.single('Topping Oreo', 2)]);

      expect((await periodReport(december)).total, 9000);
      expect((await periodReport(ReportPeriod.today('2027-01-01'))).total,
          18000);
      expect(
          (await periodReport(ReportPeriod('2026-12-31', '2027-01-01'))).total,
          27000);
    });

    test('shift: dibuka atau punya transaksi dalam periode', () async {
      await busyDays();
      Future<List<String>> names(int from, int to) async =>
          (await periodReport(
                  ReportPeriod('2026-12-$from', '2026-12-$to')))
              .shifts
              .map((s) => s.user.name)
              .toList();
      expect(await names(17, 17), isEmpty);
      expect(await names(18, 18), ['Sari']);
      expect(await names(19, 19), ['Budi']);
      // Dibuka tanggal 19, tapi menjual tanggal 20.
      expect(await names(20, 20), ['Budi']);
      expect(await names(21, 21), isEmpty);
      expect(await names(18, 21), ['Sari', 'Budi']);
    });

    test('sisa dihitung = entri terbaru per tanggal', () async {
      for (final (day, leftovers) in [(18, [4, 3]), (19, [5])]) {
        shop.now = wib(day, 9);
        await shop.produce({'Donat': 5});
        for (final left in leftovers) {
          shop.now += 60000;
          final shift =
              await shop.shifts.openShift(user: shop.sari, openingCash: 0);
          await shop.shifts.closeShift(
              actor: shop.sari,
              shiftId: shift.id,
              countedCash: 0,
              leftovers: shop.counts({'Donat': left}));
        }
      }
      expect(
          (await periodReport(december)).stock.map((s) =>
              (s.businessDate, s.opening, s.expected, s.counted, s.closing)),
          [('2026-12-18', 0, 5, 3, 3), ('2026-12-19', 3, 8, 5, 5)]);
    });
  });

  test('jumlah stok periode: sisa awal, pergerakan, dan sisa akhir', () async {
    await busyDays();
    (String, int?, int, int, int, int?, int?) row(StockTotal t) => (
          t.name,
          t.opening,
          t.produced,
          t.sold,
          t.discarded,
          t.difference,
          t.closing,
        );
    expect((await periodReport(december)).stockTotals.map(row), [
      ('Donat', 0, 45, 11, 0, -1, 33),
      ('Bomboloni', 0, 5, 0, 0, 0, 5),
    ]);
    expect(
        (await periodReport(ReportPeriod.today('2026-12-20')))
            .stockTotals
            .map(row),
        [
          ('Donat', 29, 5, 1, 0, null, 33),
          ('Bomboloni', 5, 0, 0, 0, null, 5),
        ]);
    // Tanggal yang belum tiba.
    expect((await periodReport(ReportPeriod.today('2026-12-21'))).stockTotals,
        isEmpty);
  });

  group('Excel', () {
    Future<Uint8List> excelOf(ReportPeriod period) async =>
        buildReportExcel(await periodReport(period));

    test('total di semua lembar = laporan; void tampil tapi tidak terhitung',
        () async {
      await busyDays();
      final report = await periodReport(december);
      final bytes = buildReportExcel(report);
      expect(Excel.decodeBytes(bytes).tables.keys,
          ['Ringkasan', 'Transaksi', 'Item', 'Shift', 'Stok']);

      final summary = SheetReader(bytes, 'Ringkasan');
      int value(String label) => (summary.valueOf(label) as IntCellValue).value;
      expect(value('Total penjualan'), report.total);
      expect(value('Jumlah transaksi'), report.saleCount);
      expect(value('Tunai'), 58000);
      expect(value('QRIS'), 21000);
      expect(value('Jumlah void'), 1);
      expect(value('Nilai void'), 49000);

      final sales = SheetReader(bytes, 'Transaksi');
      expect(sales.sum('Total'), report.total);
      expect(sales.sum('Nilai dibatalkan'), report.voidedTotal);
      expect(sales.numbers('Total'), [58000, null, 12000, 9000]);
      expect(sales.texts('Status'),
          ['Selesai', 'DIBATALKAN', 'Selesai', 'Selesai']);
      expect(sales.texts('Alasan void')[1], 'Salah input');
      expect(sales.numbers('Uang diterima').first, 100000);
      expect(sales.numbers('Kembalian').first, 42000);
      expect(sales.column('Tanggal').first,
          const DateCellValue(year: 2026, month: 12, day: 18));
      expect(sales.column('Jam (WIB)').first, const TimeCellValue(hour: 20));

      final items = SheetReader(bytes, 'Item');
      expect(items.sum('Subtotal'), report.total);
      expect(items.sum('Subtotal dibatalkan'), report.voidedTotal);
      expect(items.sum('Jumlah'),
          report.products.fold<int>(0, (t, p) => t + p.qty));
      expect(items.sum('Pcs rasa'),
          report.flavors.fold<int>(0, (t, f) => t + f.qty));
      expect((items.sum('Jumlah dibatalkan'), items.sum('Pcs dibatalkan')),
          (2, 7));
    });

    test('paket: harga sekali di baris paket, rasa hanya pcs', () async {
      await busyDays();
      final items = SheetReader(
          await excelOf(ReportPeriod.today('2026-12-18')), 'Item');
      expect(items.texts('Produk'), [
        'Donat Topping',
        'Paket Mix Donat',
        'Paket Mix Donat',
        'Paket Mix Donat',
      ]);
      expect(items.texts('Rasa'),
          ['Topping Oreo', null, 'Klasik Original', 'Topping Oreo']);
      expect(items.numbers('Jumlah'), [2, 1, null, null]);
      expect(items.numbers('Harga'), [9000, 40000, null, null]);
      expect(items.numbers('Subtotal'), [18000, 40000, null, null]);
      expect(items.numbers('Pcs rasa'), [2, null, 3, 3]);
    });

    test('shift terbuka ditandai, yang lewat tengah malam lengkap', () async {
      await busyDays();
      final bytes = await excelOf(december);
      final shifts = SheetReader(bytes, 'Shift');
      expect(shifts.texts('Kasir'), ['Sari', 'Budi']);
      expect(shifts.texts('Status'), ['Ditutup', 'MASIH TERBUKA']);
      expect(shifts.column('Tutup (WIB)'), [
        const DateTimeCellValue(
            year: 2026, month: 12, day: 19, hour: 0, minute: 5),
        null,
      ]);
      expect(shifts.numbers('Modal'), [50000, 0]);
      expect(shifts.numbers('Kas seharusnya'), [108000, null]);
      expect(shifts.numbers('Hitungan'), [107000, null]);
      expect(shifts.numbers('Selisih'), [-1000, null]);
      expect(SheetReader(bytes, 'Ringkasan').texts('Nilai'),
          contains(contains('shift terbuka')));
    });

    test('stok per tanggal; belum dihitung = kosong, bukan 0', () async {
      await busyDays();
      final stock = SheetReader(await excelOf(december), 'Stok');
      DateCellValue day(int d) => DateCellValue(year: 2026, month: 12, day: d);
      expect(stock.column('Tanggal'),
          [for (final d in [18, 18, 19, 19, 20, 20]) day(d)]);
      expect(stock.titles, isNot(contains('Rasa')));
      expect(stock.texts('Stok'),
          [for (var i = 0; i < 3; i++) ...['Donat', 'Bomboloni']]);
      expect(stock.numbers('Sisa kemarin'), [0, 0, 12, 5, 29, 5]);
      expect(stock.numbers('Produksi'), [20, 5, 20, 0, 5, 0]);
      expect(stock.numbers('Terjual'), [8, 0, 2, 0, 1, 0]);
      expect(stock.numbers('Dibuang'), [0, 0, 0, 0, 0, 0]);
      expect(stock.numbers('Sisa menurut aplikasi'), [12, 5, 30, 5, 33, 5]);
      expect(stock.numbers('Sisa dihitung'), [null, null, 11, 5, null, null]);
      expect(stock.numbers('Selisih'), [null, null, -1, 0, null, null]);
      expect(stock.numbers('Sisa akhir'), [12, 5, 29, 5, 33, 5]);
    });

    test('teks pengguna tetap teks, utuh, dan tidak merusak berkas', () async {
      const texts = {
        '=1+1': '=1+1',
        '+62 812': '+62 812',
        '-5': '-5',
        '@SUM(A1)': '@SUM(A1)',
        '007': '007',
        '<b>&"\'': '<b>&"\'',
        'donat 🍩': 'donat 🍩',
        'a\u0000b\u0001\u001F\uFFFFc': 'abc',
        'baris 1\r\nbaris 2': 'baris 1\nbaris 2',
      };
      await shop.settings.setStoreName(actor: shop.owner, name: '=A1 & <toko>');
      final cashier = await shop.addCashier('=SUM(A1)', '2222');
      await shop.shifts.openShift(user: cashier, openingCash: 0);
      await shop.produce({'Donat': 50});
      for (final text in texts.keys) {
        final cart = shop.cart([shop.single('Topping Oreo', 1)]);
        await shop.sales.checkout(
            cashier: cashier,
            cart: Cart(id: cart.id, lines: cart.lines, note: text),
            payment: PaymentInput.qris(reference: text));
        await shop.voidSale(cart.id, actor: cashier, reason: text);
      }

      final bytes = await excelOf(december);
      final sales = SheetReader(bytes, 'Transaksi');
      for (final title in ['Catatan', 'Referensi QRIS', 'Alasan void']) {
        expect(sales.texts(title), texts.values, reason: title);
      }
      expect(sales.texts('Kasir'), everyElement('=SUM(A1)'));
      expect(SheetReader(bytes, 'Ringkasan').valueOf('Nama toko'),
          TextCellValue('=A1 & <toko>'));
      for (final sheet in Excel.decodeBytes(bytes).tables.values) {
        final values = sheet.rows.expand((row) => row).map((c) => c?.value);
        expect(values.whereType<FormulaCellValue>(), isEmpty);
      }
    });

    test('periode tanpa transaksi tetap sah', () async {
      final bytes = await excelOf(ReportPeriod.today('2026-12-19'));
      final summary = SheetReader(bytes, 'Ringkasan');
      expect(summary.valueOf('Total penjualan'), const IntCellValue(0));
      expect(summary.valueOf('Nama toko'), TextCellValue('Toko Donat'));
      for (final name in ['Transaksi', 'Item', 'Shift', 'Stok']) {
        final reader = SheetReader(bytes, name);
        expect(reader.sheet.maxRows, 1, reason: name);
        expect(reader.sheet.frozenRows, 1);
      }
    });
  });

  group('PDF', () {
    test('A4, sah tanpa transaksi, dan bertambah halaman', () async {
      final empty = await buildReportPdf(
          await periodReport(ReportPeriod.today('2026-12-19')), await fonts());
      expect(latin1.decode(empty), startsWith('%PDF-'));
      expect(latin1.decode(empty),
          matches(RegExp(r'/MediaBox\s*\[\s*0 0 595\.2\d* 841\.8\d*\s*\]')));
      expect(pagesOf(empty), 1);

      await busyDays();
      final month = await buildReportPdf(
          await periodReport(december), await fonts());
      expect(pagesOf(month), 2);
      final year = await buildReportPdf(
          await periodReport(ReportPeriod('2026-01-01', '2026-12-31')),
          await fonts());
      expect(pagesOf(year), greaterThan(10));
    });

    test('emoji, karakter kontrol, dan nama sangat panjang tidak gagal',
        () async {
      final cashier = await shop.addCashier('🍩' * 3 + 'x' * 3000, '2222');
      await shop.settings.setStoreName(
          actor: shop.owner, name: 'Donat 🍩\u0001 ${'panjang ' * 1000}');
      await shop.shifts.openShift(user: cashier, openingCash: 0);
      await shop.produce({'Donat': 1});
      await shop.sell([shop.single('Topping Oreo', 1)], cashier: cashier);
      final pdf = await buildReportPdf(
          await periodReport(ReportPeriod.today('2026-12-19')), await fonts());
      expect(pagesOf(pdf), 1);
    });
  });

  group('unduh', () {
    Future<ExportResult> export(
      User actor, {
      ExportFormat format = ExportFormat.xlsx,
      ExportMethod method = ExportMethod.simpan,
    }) =>
        service.export(
            actor: actor, period: december, format: format, method: method);

    test('simpan dan bagikan: berkas benar dan tercatat', () async {
      await busyDays();
      expect(await export(shop.owner), ExportResult.saved);
      expect(
          await export(shop.owner,
              format: ExportFormat.pdf, method: ExportMethod.bagikan),
          ExportResult.shared);

      final excel = output.saved.single;
      expect(excel.name, 'laporan_2026-12-01_2026-12-31.xlsx');
      expect(excel.mimeType, contains('spreadsheetml'));
      expect(SheetReader(excel.bytes, 'Transaksi').sum('Total'), 79000);
      final pdf = output.shared.single;
      expect(pdf.name, 'laporan_2026-12-01_2026-12-31.pdf');
      expect(latin1.decode(pdf.bytes), startsWith('%PDF-'));

      final log = await shop.audit('export_report');
      expect(log.map((l) => l.userId), everyElement(shop.owner.id));
      expect(log.map((l) => jsonDecode(l.detail!)), [
        {
          'format': 'xlsx',
          'from': '2026-12-01',
          'to': '2026-12-31',
          'cara': 'simpan',
        },
        {
          'format': 'pdf',
          'from': '2026-12-01',
          'to': '2026-12-31',
          'cara': 'bagikan',
        },
      ]);
    });

    test('dibatalkan: tidak tercatat', () async {
      output.cancel = true;
      for (final method in ExportMethod.values) {
        expect(await export(shop.owner, method: method),
            ExportResult.cancelled);
      }
      expect(await shop.audit('export_report'), isEmpty);
    });

    test('kasir dan owner nonaktif ditolak di setiap langkah', () async {
      final rina = await shop.auth.addUser(
          actor: shop.owner, name: 'Rina', role: 'owner', pin: '5678');
      await shop.auth
          .setActive(actor: shop.owner, userId: rina.id, active: false);
      for (final actor in [
        shop.sari,
        rina,
        // Data sesi palsu tidak dipercaya.
        shop.sari.copyWith(role: 'owner'),
      ]) {
        final denied = throwsApp('Hanya owner');
        await expectLater(
            shop.reports.period(actor: actor, period: december), denied);
        await expectLater(
            service.buildFile(
                actor: actor, period: december, format: ExportFormat.pdf),
            denied);
        await expectLater(export(actor), denied);
        await expectLater(
            shop.reports.recordExport(
                actor: actor,
                period: december,
                format: ExportFormat.xlsx,
                method: ExportMethod.simpan),
            denied);
      }
      expect([...output.saved, ...output.shared], isEmpty);
      expect(await shop.audit('export_report'), isEmpty);
    });

    test('lewat provider', () async {
      final container = ProviderContainer(overrides: [
        databaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => shop.now),
        reportFileOutputProvider.overrideWithValue(output),
      ]);
      addTearDown(container.dispose);
      await container.read(reportExportServiceProvider).export(
          actor: shop.owner,
          period: december,
          format: ExportFormat.xlsx,
          method: ExportMethod.simpan);
      expect(output.saved, hasLength(1));
      expect((await shop.audit('export_report')).single.createdAt, shop.now);
    });
  });

  group('keluar dari aplikasi', () {
    const device = DeviceReportFileOutput();
    const dialog = MethodChannel('flutter_file_dialog');
    const share = MethodChannel('dev.fluttercommunity.plus/share');
    const paths = MethodChannel('plugins.flutter.io/path_provider');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final file = ReportFile(
        name: 'laporan_2026-12-01_2026-12-31.pdf',
        mimeType: ExportFormat.pdf.mimeType,
        bytes: Uint8List.fromList([1, 2, 3]));

    tearDown(() {
      for (final channel in [dialog, share, paths]) {
        messenger.setMockMethodCallHandler(channel, null);
      }
    });

    test('simpan: nama, isi, dibatalkan, dan gagal', () async {
      Object? answer = '/Download/laporan.pdf';
      Map<Object?, Object?>? sent;
      messenger.setMockMethodCallHandler(dialog, (call) async {
        sent = call.arguments as Map;
        if (answer case final PlatformException e) throw e;
        return answer;
      });
      expect(await device.save(file), isTrue);
      expect(sent!['fileName'], file.name);
      expect(sent!['data'], file.bytes);
      expect(sent!['mimeTypesFilter'], ['application/pdf']);

      answer = null;
      expect(await device.save(file), isFalse);
      answer = PlatformException(code: 'activity_not_found');
      await expectLater(device.save(file), throwsApp('Coba Bagikan'));
      answer = PlatformException(code: 'file_copy_failed');
      await expectLater(device.save(file), throwsApp('gagal disimpan'));
    });

    test('bagikan: hanya berkas terbaru yang tersisa, dan dibatalkan',
        () async {
      final temp = await Directory.systemTemp.createTemp('kasir_tes');
      addTearDown(() => temp.delete(recursive: true));
      messenger.setMockMethodCallHandler(paths, (_) async => temp.path);
      var answer = 'com.whatsapp';
      String? path;
      messenger.setMockMethodCallHandler(share, (call) async {
        path = ((call.arguments as Map)['paths'] as List).single as String;
        return answer;
      });
      expect(await device.share(file), isTrue);
      expect(path, endsWith('/laporan_2026-12-01_2026-12-31.pdf'));
      expect(await File(path!).readAsBytes(), file.bytes);

      answer = '';
      final second = ReportFile(
          name: 'lain.pdf', mimeType: file.mimeType, bytes: file.bytes);
      expect(await device.share(second), isFalse);
      expect(
          [for (final f in File(path!).parent.listSync()) f.path], [path]);
    });
  });

  test('sisa dihitung di stok tanpa produksi bersih tetap tampil', () async {
    await db.into(db.stockDays).insert(StockDaysCompanion.insert(
          id: 'x',
          stockItemId: menuId('stock', 'Donat'),
          businessDate: '2026-12-19',
          leftoverQty: const Value(2),
          deviceId: 'd',
          createdAt: shop.now,
        ));
    final stock = (await periodReport(december)).stock.single;
    expect((stock.level.produced, stock.counted, stock.difference), (0, 2, 2));
  });
}
