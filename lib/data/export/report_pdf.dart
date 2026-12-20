import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/format.dart';
import '../../core/time.dart';
import '../repositories/report_repository.dart';
import 'export_text.dart';

/// Font laporan (TTF). Font bawaan paket pdf hanya Latin-1.
typedef ReportFonts = ({Uint8List regular, Uint8List bold});

/// Isi Ringkasan sebagai PDF A4. Butuh initializeDateFormatting('id_ID') di
/// isolate yang sama.
Future<Uint8List> buildReportPdf(PeriodReport report, ReportFonts fonts) {
  final regular = ByteData.sublistView(fonts.regular);
  final supported = TtfParser(regular).charToGlyphIndexMap;
  String text(String value) => _printable(value, supported);

  final period = report.period;
  final from = formatBusinessDate(period.from);
  final periodLabel = period.from == period.to
      ? from
      : '$from s.d. ${formatBusinessDate(period.to)}';

  final document = pw.Document(
    title: 'Laporan penjualan ${period.from} s.d. ${period.to}',
    theme: pw.ThemeData.withFont(
      base: pw.Font.ttf(regular),
      bold: pw.Font.ttf(ByteData.sublistView(fonts.bold)),
    ).copyWith(defaultTextStyle: const pw.TextStyle(fontSize: 10)),
  );
  document.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(40),
    // Bawaannya 20 halaman; periode panjang boleh lebih.
    maxPages: 1000,
    footer: (context) => pw.Container(
      alignment: pw.Alignment.centerRight,
      margin: const pw.EdgeInsets.only(top: 8),
      child: pw.Text(
        'Laporan $periodLabel · '
        'Halaman ${context.pageNumber} dari ${context.pagesCount}',
        style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
      ),
    ),
    build: (_) => [
      pw.Text('Laporan penjualan',
          style: const pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 4),
      pw.Text(text(report.storeName), style: const pw.TextStyle(fontSize: 12)),
      pw.Text(periodLabel),
      pw.SizedBox(height: 12),
      _table(
        ['Ringkasan', 'Nilai'],
        [
          ['Total penjualan', formatRupiah(report.total)],
          ['Jumlah transaksi', '${report.saleCount}'],
          ['Tunai', formatRupiah(report.methodTotal('cash'))],
          ['QRIS', formatRupiah(report.methodTotal('qris'))],
          ['Jumlah void', '${report.voidedCount}'],
          ['Nilai void', formatRupiah(report.voidedTotal)],
        ],
      ),
      pw.SizedBox(height: 8),
      for (final note in reportNotes(report))
        pw.Text(note,
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
      ..._section('Total per hari', [
        'Tanggal',
        'Transaksi',
        'Total',
      ], [
        for (final day in report.days)
          [
            formatBusinessDate(day.businessDate),
            '${day.count}',
            formatRupiah(day.total),
          ],
      ]),
      ..._section('Total per produk', [
        'Produk',
        'Jumlah',
        'Total',
      ], [
        for (final product in report.products)
          [text(product.name), '${product.qty}', formatRupiah(product.total)],
      ]),
      ..._section('Total per kasir', [
        'Kasir',
        'Transaksi',
        'Total',
      ], [
        for (final cashier in report.cashiers)
          [text(cashier.name), '${cashier.count}', formatRupiah(cashier.total)],
      ]),
      ..._stockSections(report, text),
    ],
  ));
  return document.save();
}

/// Satu hari: semua angka tiap stok. Banyak hari: sisa awal, jumlah pergerakan,
/// dan sisa akhir supaya tetap ringkas; rincian tiap tanggal ada di Excel. Karena
/// selisih lebih dan kurang bisa saling menutupi dalam jumlah, tanggal yang
/// selisih didaftar terpisah.
List<pw.Widget> _stockSections(
    PeriodReport report, String Function(String) text) {
  String number(int? value) => value == null ? '-' : '$value';
  pw.Widget note(String note) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 4),
        child: pw.Text(note,
            style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
      );

  if (report.period.from == report.period.to) {
    return [
      ..._section('Stok', [
        'Stok',
        'Sisa kemarin',
        'Produksi',
        'Terjual',
        'Dibuang',
        'Sisa menurut aplikasi',
        'Sisa dihitung',
        'Selisih',
        'Sisa akhir',
      ], [
        for (final row in report.stock)
          [
            text(row.name),
            number(row.opening),
            '${row.level.produced}',
            '${row.level.sold}',
            '${row.level.discarded}',
            '${row.expected}',
            number(row.counted),
            number(row.difference),
            number(row.closing),
          ],
      ], empty: 'Tidak ada catatan stok.'),
      if (report.stock.any((r) => r.counted == null))
        note('Tanda "-" berarti sisanya belum dihitung.'),
    ];
  }

  final different = [
    for (final row in report.stock)
      if ((row.difference ?? 0) != 0) row,
  ];
  return [
    ..._section('Stok', [
      'Stok',
      'Sisa awal',
      'Produksi',
      'Terjual',
      'Dibuang',
      'Selisih',
      'Sisa akhir',
    ], [
      for (final total in report.stockTotals)
        [
          text(total.name),
          number(total.opening),
          '${total.produced}',
          '${total.sold}',
          '${total.discarded}',
          number(total.difference),
          number(total.closing),
        ],
    ], empty: 'Tidak ada catatan stok.'),
    if (different.isNotEmpty)
      ..._section('Tanggal dengan selisih stok', [
        'Tanggal',
        'Stok',
        'Sisa menurut aplikasi',
        'Sisa dihitung',
        'Selisih',
      ], [
        for (final row in different)
          [
            formatBusinessDate(row.businessDate),
            text(row.name),
            '${row.expected}',
            number(row.counted),
            number(row.difference),
          ],
      ]),
  ];
}

/// Bagian berjudul; pindah halaman bila sisa tempatnya hanya cukup untuk judul.
List<pw.Widget> _section(
        String title, List<String> headers, List<List<String>> rows,
        {String empty = 'Tidak ada penjualan.'}) =>
    [
      pw.NewPage(freeSpace: 90),
      pw.SizedBox(height: 16),
      pw.Text(title,
          style: const pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 4),
      if (rows.isEmpty) pw.Text(empty) else _table(headers, rows),
    ];

/// Kolom pertama teks, sisanya angka rata kanan. Judul kolom diulang di tiap
/// halaman.
pw.Widget _table(List<String> headers, List<List<String>> rows) =>
    pw.TableHelper.fromTextArray(
      headers: [
        headers.first,
        // Teks sendiri supaya judul yang turun baris tetap rata kanan.
        for (final title in headers.skip(1))
          pw.Text(title, style: _headerStyle, textAlign: pw.TextAlign.right),
      ],
      data: rows,
      border: const pw.TableBorder(
        horizontalInside: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
        bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
      ),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      headerStyle: _headerStyle,
      headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
      headerAlignment: pw.Alignment.centerLeft,
      headerAlignments: _numbersRight(headers.length),
      cellAlignments: _numbersRight(headers.length),
      columnWidths: {
        0: const pw.FlexColumnWidth(3),
        for (var i = 1; i < headers.length; i++) i: const pw.FlexColumnWidth(2),
      },
    );

const _headerStyle =
    pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold);

Map<int, pw.Alignment> _numbersRight(int columns) => {
      for (var i = 1; i < columns; i++) i: pw.Alignment.centerRight,
    };

/// Nama dalam satu baris. Rangkaian karakter yang tidak ada di font (misal
/// emoji) menjadi satu "?", dan yang sangat panjang dipotong karena satu baris
/// tabel tidak bisa lebih tinggi dari satu halaman.
String _printable(String text, Map<int, int> supported) {
  final result = StringBuffer();
  var replaced = false;
  for (final rune in cleanText(text).replaceAll(RegExp(r'\s+'), ' ').runes) {
    if (result.length >= _maxName) {
      result.write('…');
      break;
    }
    final known = supported.containsKey(rune);
    if (known) {
      result.writeCharCode(rune);
    } else if (!replaced) {
      result.write('?');
    }
    replaced = !known;
  }
  return result.toString();
}

const _maxName = 150;
