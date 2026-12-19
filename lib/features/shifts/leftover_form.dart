import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/time.dart';
import '../../data/repositories/stock_repository.dart';

/// Isian sisa donat per rasa yang diproduksi pada [businessDate].
class LeftoverForm extends StatelessWidget {
  const LeftoverForm({
    super.key,
    required this.businessDate,
    required this.flavors,
    required this.inputOf,
    required this.enabled,
    required this.onChanged,
  });

  /// Tanggal shift dibuka, bisa kemarin bila ditutup lewat tengah malam.
  final String businessDate;
  final List<FlavorName> flavors;
  final TextEditingController Function(String flavorId) inputOf;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final date = formatBusinessDate(businessDate);
    if (flavors.isEmpty) {
      return Text('Tidak ada produksi pada $date, jadi sisa donat tidak perlu '
          'diisi.');
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Sisa donat', style: Theme.of(context).textTheme.titleLarge),
        Text('Hitung yang tersisa dari produksi $date. Isi 0 kalau habis.'),
        const SizedBox(height: 8),
        for (final flavor in flavors)
          _LeftoverRow(
            key: ValueKey(flavor.flavorId),
            name: flavor.name,
            input: inputOf(flavor.flavorId),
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
