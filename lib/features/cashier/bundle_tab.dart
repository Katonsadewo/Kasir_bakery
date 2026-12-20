import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/providers.dart';
import 'bundle_picker_screen.dart';

/// Daftar paket. Ketuk untuk memilih rasanya.
class BundleTab extends ConsumerWidget {
  const BundleTab({super.key, required this.menu});

  final MenuData menu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stock = ref.watch(availabilityProvider(null));
    if (stock == null) return const SizedBox.shrink();
    if (menu.bundles.isEmpty) {
      return const Center(child: Text('Belum ada paket yang dijual.'));
    }
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (final bundle in menu.bundles)
          _BundleCard(
            bundle: bundle,
            block: stock.bundleBlock(bundle.items),
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) =>
                    BundlePickerScreen(menu: menu, bundle: bundle))),
          ),
      ],
    );
  }
}

class _BundleCard extends StatelessWidget {
  const _BundleCard({
    required this.bundle,
    required this.block,
    required this.onTap,
  });

  final BundleWithItems bundle;

  /// Alasan paket ini tidak bisa dipilih; null bila bisa.
  final String? block;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final block = this.block;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        minTileHeight: 72,
        enabled: block == null,
        onTap: onTap,
        // Alasannya tidak ikut redup supaya tetap terbaca.
        title: Opacity(
          opacity: block == null ? 1 : 0.5,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(bundle.product.name, style: theme.textTheme.titleMedium),
              Text([for (final i in bundle.items) '${i.qty} ${i.name}']
                  .join(' + '), style: theme.textTheme.bodyMedium),
              Text(formatRupiah(bundle.product.price),
                  style: theme.textTheme.titleMedium),
            ],
          ),
        ),
        subtitle: block == null
            ? null
            : Text(block, style: TextStyle(color: theme.colorScheme.error)),
        trailing: block == null ? const Icon(Icons.chevron_right) : null,
      ),
    );
  }
}
