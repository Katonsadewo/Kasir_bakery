import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

/// Isian uang rupiah: hanya angka, titik ribuan otomatis.
class MoneyField extends StatelessWidget {
  const MoneyField({
    super.key,
    required this.label,
    required this.onChanged,
    this.helperText,
  });

  final String label;
  final String? helperText;

  /// null bila isian kosong, supaya "belum diisi" beda dengan Rp 0.
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      autofocus: true,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(9),
        _ThousandsFormatter(),
      ],
      style: const TextStyle(fontSize: 24),
      decoration: InputDecoration(
        labelText: label,
        helperText: helperText,
        helperMaxLines: 3,
        prefixText: 'Rp ',
        border: const OutlineInputBorder(),
      ),
      onChanged: (text) => onChanged(int.tryParse(text.replaceAll('.', ''))),
    );
  }
}

class _ThousandsFormatter extends TextInputFormatter {
  static final _format = NumberFormat.decimalPattern('id_ID');

  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final number = int.tryParse(newValue.text.replaceAll('.', ''));
    if (number == null) return TextEditingValue.empty;
    final text = _format.format(number);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
