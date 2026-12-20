import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/widgets/stock_ring_image.dart';
import '../../data/providers.dart';

/// Sisa tiap stok induk, sudah dikurangi isi keranjang. Selalu terlihat di atas
/// layar kasir, di semua tab. Sisa menu lain ada di kotak rasanya.
class StockBar extends ConsumerWidget {
  const StockBar({super.key, required this.width, required this.compact});

  final double width;

  /// Satu baris tipis, untuk layar yang pendek.
  final bool compact;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stock = ref.watch(availabilityProvider(null));
    final levels = stock?.sharedLevels ?? const [];
    if (stock == null || levels.isEmpty) return const SizedBox.shrink();

    final columns = (width ~/ 150).clamp(1, levels.length);
    final cardWidth = (width - _gap * (columns - 1)) / columns;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: _gap,
        runSpacing: _gap,
        children: [
          for (final level in levels)
            SizedBox(
              // Dibulatkan ke bawah supaya pasti muat sebaris.
              width: cardWidth.floorToDouble(),
              child: StockCard(
                level: level,
                left: stock.left(level.stockItemId),
                compact: compact,
              ),
            ),
        ],
      ),
    );
  }
}

/// Sisa satu stok induk dengan cincinnya. Tulisan diperkecil bila tidak muat.
class StockCard extends StatelessWidget {
  const StockCard(
      {super.key,
      required this.level,
      required this.left,
      this.compact = false});

  final StockLevel level;

  /// Sudah dikurangi keranjang.
  final int left;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final labels = [
      Text(level.name,
          style: text.bodySmall?.copyWith(color: AppColors.onPinkMuted)),
      Text('$left sisa',
          style: text.titleMedium?.copyWith(
            fontSize: compact ? 15 : 18,
            fontWeight: FontWeight.w800,
            color: left == 0 ? AppColors.error : null,
          )),
    ];
    return Semantics(
      label: 'Sisa ${level.name} $left',
      excludeSemantics: true,
      child: Container(
        padding: EdgeInsets.symmetric(horizontal: 12, vertical: compact ? 4 : 8),
        decoration: BoxDecoration(
            color: AppColors.pinkSoft, borderRadius: BorderRadius.circular(16)),
        child: Row(
          spacing: 10,
          children: [
            StockRingImage(
                fill: level.ring(left: left).fill,
                shape: level.shape,
                size: compact ? 24 : 40),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: compact
                    ? Row(spacing: 6, children: labels)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: labels),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
