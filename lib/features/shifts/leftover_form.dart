import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';
import '../../data/repositories/stock_repository.dart';

/// Isian sisa semua stok yang wajib dihitung, dikelompokkan per kategori. Angka
/// aplikasi sengaja tidak ditampilkan.
class LeftoverForm extends ConsumerWidget {
  const LeftoverForm({
    super.key,
    required this.items,
    required this.inputOf,
    required this.enabled,
    required this.onChanged,
  });

  final List<StockItemName> items;
  final TextEditingController Function(String stockItemId) inputOf;
  final bool enabled;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (items.isEmpty) {
      return const Text('Tidak ada stok yang perlu dihitung.');
    }
    final levels = ref.watch(todayStockProvider).valueOrNull ?? const {};
    final text = Theme.of(context).textTheme;

    final groups = <String?, List<StockItemName>>{};
    for (final item in items) {
      final level = levels[item.stockItemId];
      // Null = stok induk, yang selalu paling atas.
      final title = level == null || level.isShared
          ? null
          : level.isRetired
              ? 'Rasa yang sudah pindah'
              : level.categoryName;
      (groups[title] ??= []).add(item);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Sisa stok', style: text.titleLarge),
        const Text('Hitung semua pcs yang tersisa sekarang. Isi 0 kalau '
            'habis. '
            'Stok berikutnya mulai dari hitungan ini.'),
        const SizedBox(height: 8),
        for (final MapEntry(key: title, value: items) in groups.entries) ...[
          if (title != null) ...[
            const SizedBox(height: 16),
            Text(title, style: text.titleLarge),
          ],
          for (final item in items)
            _LeftoverRow(
              key: ValueKey(item.stockItemId),
              name: item.name,
              input: inputOf(item.stockItemId),
              enabled: enabled,
              onChanged: onChanged,
            ),
        ],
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
              // Tanpa akhiran "pcs": di teks besar angkanya jadi terpotong.
              decoration:
                  const InputDecoration(border: OutlineInputBorder()),
              onChanged: (_) => onChanged(),
            ),
          ),
        ],
      ),
    );
  }
}
