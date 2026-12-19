import 'package:intl/intl.dart';

final _rupiah = NumberFormat.currency(
  locale: 'id_ID',
  symbol: 'Rp ',
  decimalDigits: 0,
);

/// 16000 -> "Rp 16.000". Uang selalu INTEGER rupiah.
String formatRupiah(int amount) => _rupiah.format(amount);

/// Nama cara bayar: cash atau qris.
String paymentMethodLabel(String method) =>
    method == 'cash' ? 'Tunai' : 'QRIS';
