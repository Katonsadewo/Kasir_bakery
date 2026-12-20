import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../data/providers.dart';
import 'bundle_picker_screen.dart';

/// Isi paket dengan nama pendek, misal "3 Klasik + 3 Topping".
String bundleContents(MenuData menu, BundleWithItems bundle) => [
      for (final item in bundle.items)
        '${item.qty} ${menu.singles.firstWhere((s) => s.product.id == item.productId).name}',
    ].join(' + ');

/// Daftar paket. Ketuk untuk memilih rasanya.
class BundleTab extends ConsumerWidget {
  const BundleTab({super.key, required this.menu});

  final MenuData menu;

  static const _gap = 8.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stock = ref.watch(availabilityProvider(null));
    if (stock == null) return const SizedBox.shrink();
    if (menu.bundles.isEmpty) {
      return const Center(child: Text('Belum ada paket yang dijual.'));
    }
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth - 32;
      final columns = width >= 560 ? 2 : 1;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Wrap(
          spacing: _gap,
          runSpacing: _gap,
          children: [
            for (final bundle in menu.bundles)
              SizedBox(
                width: ((width - _gap * (columns - 1)) / columns)
                    .floorToDouble(),
                child: BundleCard(
                  bundle: bundle,
                  contents: bundleContents(menu, bundle),
                  block: stock.bundleBlock(bundle.items),
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) =>
                              BundlePickerScreen(menu: menu, bundle: bundle))),
                ),
              ),
          ],
        ),
      );
    });
  }
}

class BundleCard extends StatelessWidget {
  const BundleCard({
    super.key,
    required this.bundle,
    required this.contents,
    required this.block,
    required this.onTap,
  });

  final BundleWithItems bundle;
  final String contents;

  /// Alasan paket ini tidak bisa dipilih; null bila bisa.
  final String? block;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final block = this.block;
    final ink = block == null ? AppColors.ink : AppColors.muted;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: block == null,
        child: Material(
          color: block == null ? AppColors.surface : AppColors.tileOff,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: AppColors.line, width: 1.5),
          ),
          child: InkWell(
            onTap: block == null ? onTap : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(
                spacing: 12,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(bundle.product.name,
                            style: text.titleSmall?.copyWith(color: ink)),
                        Text(contents,
                            style: text.bodySmall
                                ?.copyWith(color: AppColors.muted)),
                        if (block != null)
                          Text(block,
                              style: text.labelSmall
                                  ?.copyWith(color: AppColors.error)),
                      ],
                    ),
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 130),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(formatRupiah(bundle.price),
                          style: text.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800, color: ink)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
