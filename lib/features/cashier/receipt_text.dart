import '../../core/format.dart';
import '../../core/time.dart';
import '../../data/repositories/sales_repository.dart';

/// Nama baris di struk: nama paket, atau nama lengkap rasa untuk satuan.
String receiptItemTitle(ReceiptItem item) =>
    item.isBundle ? item.item.productName : item.flavors.single.flavorName;

String paymentMethodLabel(String method) =>
    method == 'cash' ? 'Tunai' : 'QRIS';

/// Struk sebagai teks untuk WhatsApp (*tebal*).
String receiptText(Receipt receipt) {
  final sale = receipt.sale;
  final payment = receipt.payment;
  final note = sale.note;
  final received = payment.cashReceived;
  final change = payment.changeAmount;
  final reference = payment.reference;
  final voided = receipt.voided;
  return [
    '*${receipt.storeName}*',
    if (voided != null) ...[
      '*DIBATALKAN*',
      'Alasan: ${voided.reason}',
      'Dibatalkan: ${formatDateTimeWib(voided.at)} WIB',
      'Disetujui: ${voided.approvedBy}',
      '',
    ],
    'No. ${sale.receiptNo}',
    '${formatDateTimeWib(sale.createdAt)} WIB',
    'Kasir: ${receipt.cashierName}',
    '',
    for (final line in receipt.items) ...[
      '${line.item.qty}x ${receiptItemTitle(line)} = '
          '${formatRupiah(line.item.lineTotal)}',
      if (line.isBundle)
        for (final f in line.flavors) '   ${f.qty}x ${f.flavorName}',
    ],
    '',
    if (note != null) ...['Catatan: $note', ''],
    '*Total: ${formatRupiah(sale.total)}*',
    'Bayar: ${paymentMethodLabel(payment.method)}',
    if (received != null) 'Uang diterima: ${formatRupiah(received)}',
    if (change != null) 'Kembalian: ${formatRupiah(change)}',
    if (reference != null) 'Referensi: $reference',
    if (voided == null) ...['', 'Terima kasih!'],
  ].join('\n');
}
