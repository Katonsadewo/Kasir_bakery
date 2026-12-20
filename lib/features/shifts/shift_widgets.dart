import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';

/// Satu baris "label ........ nilai".
class AmountRow extends StatelessWidget {
  const AmountRow(this.label, this.value, {super.key, this.bold = false, this.color});

  final String label;
  final String value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontWeight: bold ? FontWeight.bold : null,
      color: color,
      fontSize: 16,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(flex: 3, child: Text(label, style: style)),
          const SizedBox(width: 12),
          // Diperkecil bila tidak muat, supaya angka tidak terpotong.
          Expanded(
            flex: 2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: Text(value, style: style),
            ),
          ),
        ],
      ),
    );
  }
}

/// Selisih hitungan stok: "Pas", "Kurang 1", atau "Lebih 1".
String countDifferenceLabel(int difference) => difference == 0
    ? 'Pas'
    : difference < 0
        ? 'Kurang ${-difference}'
        : 'Lebih $difference';

/// "Pas", "Kurang Rp 5.000", atau "Lebih Rp 5.000".
String differenceLabel(int difference) {
  if (difference == 0) return 'Pas';
  final amount = formatRupiah(difference.abs());
  return difference < 0 ? 'Kurang $amount' : 'Lebih $amount';
}
