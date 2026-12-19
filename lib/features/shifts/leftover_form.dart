import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/time.dart';
import '../../data/repositories/stock_repository.dart';

/// Isian sisa per stok induk yang diproduksi pada [businessDate].
class LeftoverForm extends StatelessWidget {
  const LeftoverForm({
    super.key,
    required this.businessDate,
    required this.items,
    required this.inputOf,
    required this.enabled,
    required this.onChanged,
  });

  /// Tanggal shift dibuka, bisa kemarin bila ditutup lewat tengah malam.
  final String businessDate;
  final List<StockItemName> items;
  final TextEditingController Function(String stockItemId) inputOf;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final date = formatBusinessDate(businessDate);
    if (items.isEmpty) {
      return Text('Tidak ada produksi pada $date, jadi sisanya tidak perlu '
          'diisi.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Sisa akhir hari', style: Theme.of(context).textTheme.titleLarge),
        Text('Hitung semua yang tersisa dari produksi $date, apa pun '
            'rasanya. Isi 0 kalau habis.'),
        const SizedBox(height: 8),
        for (final item in items)
          _LeftoverRow(
            key: ValueKey(item.stockItemId),
            name: item.name,
            input: inputOf(item.stockItemId),
            enabled: enabled,
            onChanged: onChanged,
          ),
      ],
    );
  }
}

class _LeftoverRow extends StatelessWidget {
  const _LeftoverRow({
    super.key,
    required this.name,
    required this.input,
    required this.enabled,
    required this.onChanged,
  });

  final String name;
  final TextEditingController input;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: Theme.of(context).textTheme.titleMedium),
                if (input.text.isEmpty) const Text('Belum diisi'),
              ],
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            width: 112,
            child: TextField(
              controller: input,
              enabled: enabled,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(4),
              ],
              decoration: const InputDecoration(
                suffixText: 'pcs',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => onChanged(),
            ),
          ),
        ],
      ),
    );
  }
}
