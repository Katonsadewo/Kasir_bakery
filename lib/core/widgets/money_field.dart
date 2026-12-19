import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

final _thousands = NumberFormat.decimalPattern('id_ID');

/// 50000 -> "50.000", bentuk teks di dalam [MoneyField].
String formatThousands(int amount) => _thousands.format(amount);

/// Isian uang rupiah: hanya angka, titik ribuan otomatis.
class MoneyField extends StatelessWidget {
  const MoneyField({
    super.key,
    required this.label,
    required this.onChanged,
    this.helperText,
    this.controller,
    this.autofocus = true,
    this.enabled = true,
    this.scrollPadding = const EdgeInsets.all(20),
  });

  final String label;
  final String? helperText;

  /// Untuk mengisi dari luar (pakai [formatThousands]); mengubahnya tidak
  /// memanggil [onChanged].
  final TextEditingController? controller;
  final bool autofocus;
  final bool enabled;

  /// Ruang yang tetap terlihat di sekitar isian saat keyboard terbuka.
  final EdgeInsets scrollPadding;

  /// null bila isian kosong, supaya "belum diisi" beda dengan Rp 0.
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      enabled: enabled,
      scrollPadding: scrollPadding,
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
  @override
  TextEditingValue formatEditUpdate(
      TextEditingValue oldValue, TextEditingValue newValue) {
    final number = int.tryParse(newValue.text.replaceAll('.', ''));
    if (number == null) return TextEditingValue.empty;
    final text = formatThousands(number);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}
