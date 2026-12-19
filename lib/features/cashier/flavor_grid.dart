import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../domain/cart.dart';
import 'cart_actions.dart';
import 'menu_groups.dart';
import 'qty_dialog.dart';

/// Isi satu tab satuan: grid kotak rasa, dikelompokkan per jenis.
class FlavorGrid extends StatelessWidget {
  const FlavorGrid({super.key, required this.tab});

  final SinglesTab tab;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    return CustomScrollView(
      slivers: [
        for (final single in tab.singles) ...[
          if (tab.showTitles)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              sliver: SliverToBoxAdapter(
                child: Text(groupTitle(single.product.name),
                    style: Theme.of(context).textTheme.titleLarge),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.all(12),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: scaler.scale(16) * 10,
                // Cukup untuk nama dua baris, harga, dan sisa stok.
                mainAxisExtent:
                    36 + scaler.scale(16) * 3 + scaler.scale(14) * 3,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: single.flavors.length,
              itemBuilder: (_, i) => FlavorTile(
                  product: single.product, flavor: single.flavors[i]),
            ),
          ),
        ],
      ],
    );
  }
}

/// Kotak satu rasa: ketuk = +1, tekan lama = ketik jumlah.
class FlavorTile extends ConsumerWidget {
  const FlavorTile({super.key, required this.product, required this.flavor});

  final Product product;
  final Flavor flavor;

  Future<void> _typeQty(
      BuildContext context, WidgetRef ref, int qty, int max) async {
    final typed = await askQty(
      context,
      title: flavorLabel(product.name, flavor.name),
      initial: qty,
      max: max,
    );
    if (typed == null || !context.mounted) return;
    await showErrors(
        context,
        ref
            .read(cartProvider.notifier)
            .setSingleQty(product, flavor, typed));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final colors = theme.colorScheme;
    final available =
        ref.watch(todayStockProvider).valueOrNull?[flavor.id]?.available ?? 0;
    final remaining = ref.watch(remainingStockProvider(null))[flavor.id] ?? 0;
    final cart = ref.watch(cartProvider).valueOrNull;
    final qty = cart?.singleLineOf(flavor.id)?.qty ?? 0;
    final inBundles = (cart?.qtyOf(flavor.id) ?? 0) - qty;
    final maxQty = max(0, available - inBundles);
    final canType = available > 0 && (maxQty > 0 || qty > 0);

    return Semantics(
      button: true,
      enabled: remaining > 0 || canType,
      child: Opacity(
        opacity: remaining > 0 ? 1 : 0.45,
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          color: qty > 0 ? colors.primaryContainer : null,
          child: InkWell(
            onTap: remaining > 0
                ? () => showErrors(context,
                    ref.read(cartProvider.notifier).addSingle(product, flavor))
                : null,
            onLongPress:
                canType ? () => _typeQty(context, ref, qty, maxQty) : null,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(flavor.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium),
                  ),
                  Text(formatRupiah(product.price),
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          available <= 0
                              ? 'Habis'
                              : remaining == 0
                                  ? 'Semua di pesanan'
                                  : 'Sisa $remaining',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      if (qty > 0)
                        Text('${qty}x',
                            style: text.titleMedium?.copyWith(
                                color: colors.primary,
                                fontWeight: FontWeight.bold)),
                    ],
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
