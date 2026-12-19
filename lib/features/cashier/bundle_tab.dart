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
    final remaining = ref.watch(remainingStockProvider(null));

    /// Sisa semua rasa satu jenis.
    int leftOf(String productId) => menu.singles
        .where((s) => s.product.id == productId)
        .expand((s) => s.flavors)
        .fold(0, (sum, f) => sum + (remaining[f.id] ?? 0));

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        for (final bundle in menu.bundles)
          _BundleCard(
            bundle: bundle,
            shortages: [
              for (final item in bundle.items)
                if (leftOf(item.productId) < item.qty)
                  '${item.name} sisa ${leftOf(item.productId)}',
            ],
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
    required this.shortages,
    required this.onTap,
  });

  final BundleWithItems bundle;

  /// Jenis yang stoknya tidak cukup; berisi berarti paket tidak bisa dipilih.
  final List<String> shortages;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = shortages.isEmpty;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          minTileHeight: 72,
          onTap: enabled ? onTap : null,
          title: Text(bundle.product.name, style: theme.textTheme.titleMedium),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text([for (final i in bundle.items) '${i.qty} ${i.name}']
                  .join(' + ')),
              Text(formatRupiah(bundle.product.price),
                  style: theme.textTheme.titleMedium),
              if (!enabled)
                Text('Stok kurang: ${shortages.join(', ')}',
                    style: TextStyle(color: theme.colorScheme.error)),
            ],
          ),
          trailing: const Icon(Icons.chevron_right),
        ),
      ),
    );
  }
}
