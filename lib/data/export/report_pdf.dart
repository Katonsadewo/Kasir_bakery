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
    ],
  ));
  return document.save();
}

/// Bagian berjudul; pindah halaman bila sisa tempatnya hanya cukup untuk judul.
List<pw.Widget> _section(
        String title, List<String> headers, List<List<String>> rows) =>
    [
      pw.NewPage(freeSpace: 90),
      pw.SizedBox(height: 16),
      pw.Text(title,
          style: const pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 4),
      if (rows.isEmpty) pw.Text('Tidak ada penjualan.') else _table(headers, rows),
    ];

/// Kolom pertama teks, sisanya angka rata kanan. Judul kolom diulang di tiap
/// halaman.
pw.Widget _table(List<String> headers, List<List<String>> rows) =>
    pw.TableHelper.fromTextArray(
      headers: headers,
      data: rows,
      border: const pw.TableBorder(
        horizontalInside: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
        bottom: pw.BorderSide(color: PdfColors.grey300, width: 0.5),
      ),
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      headerStyle: const pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold),
      headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
      headerAlignment: pw.Alignment.centerLeft,
      headerAlignments: _numbersRight(headers.length),
      cellAlignments: _numbersRight(headers.length),
      columnWidths: {
        0: const pw.FlexColumnWidth(3),
        for (var i = 1; i < headers.length; i++) i: const pw.FlexColumnWidth(2),
      },
    );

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
