import 'dart:typed_data';

import 'package:excel_community/excel_community.dart';

import '../../core/format.dart';
import '../../core/time.dart';
import '../repositories/report_repository.dart';
import '../repositories/sales_repository.dart';
import 'export_text.dart';

/// Laporan sebagai berkas .xlsx. Uang dan jumlah selalu sel angka, teks selalu
/// sel teks (tidak pernah rumus). Tidak ada baris total di lembar data, supaya
/// SUM satu kolom penuh tetap benar.
Uint8List buildReportExcel(PeriodReport report) {
  final excel = Excel.createExcel();
  // Lembar pertama menggantikan "Sheet1" bawaan.
  _summarySheet(excel, report);
  _salesSheet(excel, report);
  _itemsSheet(excel, report);
  _shiftsSheet(excel, report);
  _stockSheet(excel, report);
  return Uint8List.fromList(excel.encode()!);
}

void _summarySheet(Excel excel, PeriodReport report) {
  final sheet = _Sheet(excel, 'Ringkasan', const {
    'Ringkasan penjualan': 34,
    'Nilai': 20,
    '': 18,
  });
  sheet
    ..add([_text('Nama toko'), _text(report.storeName)])
    ..add([_text('Periode dari'), _date(report.period.from)])
    ..add([_text('Periode sampai'), _date(report.period.to)])
    ..add([_text('Total penjualan'), _number(report.total)])
    ..add([_text('Jumlah transaksi'), _number(report.saleCount)])
    ..add([_text('Tunai'), _number(report.methodTotal('cash'))])
    ..add([_text('QRIS'), _number(report.methodTotal('qris'))])
    ..add([_text('Jumlah void'), _number(report.voidedCount)])
    ..add([_text('Nilai void'), _number(report.voidedTotal)]);
  for (final note in reportNotes(report)) {
    sheet.add([_text('Keterangan'), _text(note)]);
  }

  sheet
    ..add(const [])
    ..addHeader(['Tanggal', 'Transaksi', 'Total']);
  for (final day in report.days) {
    sheet.add(
        [_date(day.businessDate), _number(day.count), _number(day.total)]);
  }
  sheet
    ..add(const [])
    ..addHeader(['Produk', 'Jumlah', 'Total']);
  for (final product in report.products) {
    sheet.add([
      _text(product.name),
      _number(product.qty),
      _number(product.total),
    ]);
  }
  sheet
    ..add(const [])
    ..addHeader(['Kasir', 'Transaksi', 'Total']);
  for (final cashier in report.cashiers) {
    sheet.add([
      _text(cashier.name),
      _number(cashier.count),
      _number(cashier.total),
    ]);
  }
}

void _salesSheet(Excel excel, PeriodReport report) {
  final sheet = _Sheet(excel, 'Transaksi', const {
    'No. struk': 20,
    'Tanggal': 12,
    'Jam (WIB)': 11,
    'Kasir': 18,
    'Metode': 10,
    'Total': 14,
    'Nilai dibatalkan': 17,
    'Uang diterima': 15,
    'Kembalian': 13,
    'Referensi QRIS': 20,
    'Status': 13,
    'Alasan void': 26,
    'Catatan': 30,
  });
  for (final receipt in report.sales) {
    final Receipt(:sale, :payment) = receipt;
    final voided = receipt.summary.isVoided;
    sheet.add([
      _text(sale.receiptNo),
      _date(sale.businessDate),
      _time(sale.createdAt),
      _text(receipt.cashierName),
      _text(paymentMethodLabel(payment.method)),
      voided ? null : _number(sale.total),
      voided ? _number(sale.total) : null,
      _number(payment.cashReceived),
      _number(payment.changeAmount),
      _text(payment.reference),
      _text(_status(voided)),
      _text(sale.voidReason),
      _text(sale.note),
    ]);
  }
}

/// Satuan = satu baris. Paket = satu baris paket dengan harganya, lalu satu
/// baris per rasa yang hanya berisi pcs, supaya harga tidak terhitung dobel.
/// Angka transaksi void ada di kolom "dibatalkan".
void _itemsSheet(Excel excel, PeriodReport report) {
  final sheet = _Sheet(excel, 'Item', const {
    'No. struk': 20,
    'Produk': 34,
    'Rasa': 28,
    'Jumlah': 10,
    'Harga': 12,
    'Subtotal': 14,
    'Pcs rasa': 11,
    'Status': 13,
    'Jumlah dibatalkan': 19,
    'Subtotal dibatalkan': 20,
    'Pcs dibatalkan': 16,
  });
  for (final receipt in report.sales) {
    final voided = receipt.summary.isVoided;

    void add(ReceiptItem line, {String? flavor, bool priced = false, int? pcs}) {
      final item = line.item;
      final qty = priced ? _number(item.qty) : null;
      final subtotal = priced ? _number(item.lineTotal) : null;
      sheet.add([
        _text(receipt.sale.receiptNo),
        _text(item.productName),
        _text(flavor),
        voided ? null : qty,
        priced ? _number(item.unitPrice) : null,
        voided ? null : subtotal,
        voided ? null : _number(pcs),
        _text(_status(voided)),
        voided ? qty : null,
        voided ? subtotal : null,
        voided ? _number(pcs) : null,
      ]);
    }

    for (final line in receipt.items) {
      if (!line.isBundle && line.flavors.length == 1) {
        final flavor = line.flavors.single;
        add(line, flavor: flavor.flavorName, priced: true, pcs: flavor.qty);
        continue;
      }
      add(line, priced: true);
      for (final flavor in line.flavors) {
        add(line, flavor: flavor.flavorName, pcs: flavor.qty);
      }
    }
  }
}

void _shiftsSheet(Excel excel, PeriodReport report) {
  final sheet = _Sheet(excel, 'Shift', const {
    'Kasir': 18,
    'Buka (WIB)': 18,
    'Tutup (WIB)': 18,
    'Modal': 14,
    'Kas seharusnya': 17,
    'Hitungan': 14,
    'Selisih': 13,
    'Status': 18,
  });
  for (final row in report.shifts) {
    final shift = row.shift;
    sheet.add([
      _text(row.user.name),
      _dateTime(shift.openedAt),
      _dateTime(shift.closedAt),
      _number(shift.openingCash),
      _number(shift.expectedCash),
      _number(shift.countedCash),
      _number(shift.cashDifference),
      _text(shift.status == 'open' ? 'MASIH TERBUKA' : 'Ditutup'),
    ]);
  }
}

void _stockSheet(Excel excel, PeriodReport report) {
  final sheet = _Sheet(excel, 'Stok', const {
    'Tanggal': 12,
    'Stok': 28,
    'Sisa kemarin': 14,
    'Produksi': 11,
    'Terjual': 11,
    'Dibuang': 11,
    'Sisa menurut aplikasi': 22,
    'Sisa dihitung': 15,
    'Selisih': 11,
    'Sisa akhir': 12,
  });
  for (final stock in report.stock) {
    sheet.add([
      _date(stock.businessDate),
      _text(stock.name),
      _number(stock.opening),
      _number(stock.level.produced),
      _number(stock.level.sold),
      _number(stock.level.discarded),
      _number(stock.expected),
      _number(stock.counted),
      _number(stock.difference),
      _number(stock.closing),
    ]);
  }
}

String _status(bool voided) => voided ? 'DIBATALKAN' : 'Selesai';

typedef _Cell = (CellValue, CellStyle);

// Format '@' (teks): isinya tetap teks walau selnya diedit di Excel.
final _textStyle = _style(NumFormat.standard_49);
final _headerStyle = _style(NumFormat.standard_49, bold: true);
final _numberStyle =
    _style(NumFormat.standard_3, align: HorizontalAlign.Right);
final _dateStyle =
    _style(const CustomDateTimeNumFormat(formatCode: 'yyyy-mm-dd'));
final _timeStyle = _style(const CustomDateTimeNumFormat(formatCode: 'hh:mm'));
final _dateTimeStyle =
    _style(const CustomDateTimeNumFormat(formatCode: 'yyyy-mm-dd hh:mm'));

CellStyle _style(
  NumFormat format, {
  bool bold = false,
  HorizontalAlign align = HorizontalAlign.Left,
}) =>
    CellStyle(
      numberFormat: format,
      bold: bold,
      horizontalAlign: align,
      fontFamily: 'Arial',
      fontSize: 10,
    );

/// Null atau kosong = sel kosong.
_Cell? _text(String? text) => text == null || text.isEmpty
    ? null
    : (TextCellValue(cleanText(text)), _textStyle);

_Cell? _number(int? value) =>
    value == null ? null : (IntCellValue(value), _numberStyle);

_Cell _date(String businessDate) =>
    (DateCellValue.fromDateTime(DateTime.parse(businessDate)), _dateStyle);

_Cell _time(int epochMs) {
  final at = toWib(epochMs);
  return (TimeCellValue(hour: at.hour, minute: at.minute), _timeStyle);
}

_Cell? _dateTime(int? epochMs) {
  if (epochMs == null) return null;
  final at = toWib(epochMs);
  return (
    DateTimeCellValue(
      year: at.year,
      month: at.month,
      day: at.day,
      hour: at.hour,
      minute: at.minute,
    ),
    _dateTimeStyle,
  );
}

/// Satu lembar: baris judul tebal yang dibekukan, lalu baris data.
class _Sheet {
  /// [columns] = judul kolom dan lebarnya.
  _Sheet(Excel excel, String name, Map<String, double> columns)
      : _sheet = excel[name] {
    addHeader(columns.keys);
    _sheet.frozenRows = 1;
    for (final (i, width) in columns.values.indexed) {
      _sheet.setColumnWidth(i, width);
    }
  }

  final Sheet _sheet;
  int _row = 0;

  void addHeader(Iterable<String> titles) => add([
        for (final title in titles)
          title.isEmpty ? null : (TextCellValue(title), _headerStyle),
      ]);

  void add(List<_Cell?> cells) {
    for (final (column, cell) in cells.indexed) {
      if (cell == null) continue;
      final (value, style) = cell;
      _sheet.updateCell(
        CellIndex.indexByColumnRow(columnIndex: column, rowIndex: _row),
        value,
        cellStyle: style,
      );
    }
    _row++;
  }
}
