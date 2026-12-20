import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';

/// Sisa tiap stok induk, sudah dikurangi isi keranjang. Selalu terlihat di atas
/// layar kasir, di semua tab. Sisa menu lain ada di kotak rasanya.
class StockBar extends ConsumerWidget {
  const StockBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stock = ref.watch(availabilityProvider(null));
    final levels = stock?.sharedLevels ?? const [];
    if (stock == null || levels.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      width: double.infinity,
      color: colors.surfaceContainerHigh,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        // Diperkecil bila tidak muat, supaya tetap satu baris dan tidak
        // menghabiskan tempat untuk menu.
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            spacing: 24,
            children: [
              for (final level in levels)
                Text(
                  'Sisa ${level.name} ${stock.left(level.stockItemId)}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: stock.left(level.stockItemId) == 0
                        ? colors.error
                        : null,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
