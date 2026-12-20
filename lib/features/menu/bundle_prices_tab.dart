import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/widgets/info_card.dart';
import '../../data/providers.dart';
import 'menu_widgets.dart';
import 'price_form_screens.dart';

/// Semua paket dengan harganya dibanding beli satuan.
class BundlePricesTab extends StatelessWidget {
  const BundlePricesTab({super.key, required this.menu, required this.canEdit});

  final FullMenu menu;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final pricier = menu.bundles.where((b) => b.priceCheck().isWarning).length;
    return MenuList(
      children: [
        if (pricier > 0) ...[
          InfoCard('$pricier paket lebih mahal daripada beli satuan dengan rasa '
              'termurah.',
              title: 'Periksa harga paket'),
          const SizedBox(height: 8),
        ],
        for (final bundle in menu.bundles)
          BundlePriceCard(
            bundle: bundle,
            notForSale: [
              for (final single in menu.singles)
                if (bundle.needs.containsKey(single.product.id) &&
                    !single.onSale)
                  single.fullName,
            ],
            canEdit: canEdit,
          ),
      ],
    );
  }
}

class BundlePriceCard extends StatelessWidget {
  const BundlePriceCard({
    super.key,
    required this.bundle,
    required this.notForSale,
    required this.canEdit,
  });

  final BundleWithItems bundle;

  /// Isi paket yang sedang tidak dijual.
  final List<String> notForSale;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final product = bundle.product;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(product.name, style: text.titleMedium),
            Text(bundleContents(bundle)),
            Text(formatRupiah(bundle.price), style: text.titleMedium),
            BundleDealLabel(bundle.priceCheck()),
            if (!bundle.onSale)
              MenuWarning(notForSale.isEmpty
                  ? 'Berhenti dijual'
                  : 'Tidak tampil di kasir: ${notForSale.join(' dan ')} '
                      'tidak dijual'),
            if (canEdit)
              MenuAction(
                'Ubah harga',
                target: product.name,
                icon: Icons.edit_outlined,
                onPressed: () =>
                    openMenuForm(context, BundlePriceScreen(bundle: bundle)),
              ),
          ],
        ),
      ),
    );
  }
}
