import 'dart:math' as math;

import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../menu/flavor_image.dart';
import 'cart_actions.dart';
import 'qty_dialog.dart';

/// Isi satu tab satuan: grid kotak rasa, dikelompokkan per sub kategori.
class FlavorGrid extends StatelessWidget {
  const FlavorGrid({super.key, required this.tab});

  final MenuTab tab;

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
                child: Text(single.name,
                    style: Theme.of(context).textTheme.titleLarge),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.all(12),
            sliver: SliverGrid.builder(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: scaler.scale(16) * 10,
                // Cukup untuk gambar, nama dua baris, dan sisa atau alasan dua
                // baris.
                mainAxisExtent: 32 +
                    math.max(_imageSize, scaler.scale(14) * 1.5) +
                    scaler.scale(16) * 3 +
                    scaler.scale(14) * 3,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
              ),
              itemCount: single.flavors.length,
              itemBuilder: (_, i) => FlavorTile(
                  single: single, flavor: single.flavors[i]),
            ),
          ),
        ],
      ],
    );
  }
}

const _imageSize = 36.0;

/// Kotak satu rasa: ketuk = +1, tekan lama = ketik jumlah atau tandai habis.
class FlavorTile extends ConsumerWidget {
  const FlavorTile({super.key, required this.single, required this.flavor});

  final SingleWithFlavors single;
  final Flavor flavor;

  String get _name => single.labelOf(flavor);

  static String _markLabel(bool soldOut) =>
      soldOut ? 'Tandai habis hari ini' : 'Tersedia lagi';

  Future<void> _mark(
      BuildContext context, WidgetRef ref, bool soldOut) async {
    final actor = context.mounted ? ref.read(sessionProvider) : null;
    if (actor == null) return;
    await showErrors(
        context,
        ref.read(stockRepositoryProvider).setFlavorSoldOut(
            actor: actor, flavorId: flavor.id, soldOut: soldOut));
  }

  Future<void> _confirmMark(
      BuildContext context, WidgetRef ref, bool soldOut) async {
    final confirmed = await askConfirm(
      context,
      title: soldOut ? 'Tandai $_name habis?' : '$_name tersedia lagi?',
      message: soldOut
          ? 'Rasa ini tidak bisa dijual lagi hari ini. Besok aktif sendiri.'
          : 'Rasa ini bisa dijual lagi selama stoknya ada.',
      action: _markLabel(soldOut),
    );
    if (confirmed && context.mounted) await _mark(context, ref, soldOut);
  }

  /// Satu dialog untuk mengetik jumlah (paling banyak [max]) dan mengubah
  /// tanda habis, sehingga menandai selalu butuh dua langkah.
  Future<void> _typeQty(BuildContext context, WidgetRef ref,
      {required int qty, required int max, required bool soldOut}) async {
    final typed = await askQty(
      context,
      title: _name,
      initial: qty,
      max: max,
      otherAction: _markLabel(!soldOut),
      onOtherAction: () => _mark(context, ref, !soldOut),
    );
    if (typed == null || !context.mounted) return;
    await showErrors(
        context,
        ref
            .read(cartProvider.notifier)
            .setSingleQty(single, flavor, typed));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stock = ref.watch(availabilityProvider(null));
    if (stock == null) return const SizedBox.shrink();
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final qty =
        ref.watch(cartProvider).valueOrNull?.singleLineOf(flavor.id)?.qty ?? 0;
    final soldOut = stock.isSoldOut(flavor.id);
    final block = stock.flavorBlock(flavor.id);
    final left = stock.leftFor(flavor.id);
    final maxQty = qty + (soldOut ? 0 : left);
    // Sisa stok induk sudah ada di bar atas.
    final ownStock = stock.levelOf(flavor.id)?.isShared == false;
    void confirmMark() => _confirmMark(context, ref, !soldOut);

    return MergeSemantics(
      child: Semantics(
        button: true,
        onLongPressHint:
            maxQty > 0 ? 'ketik jumlah atau ubah tanda habis' : _markLabel(!soldOut),
        customSemanticsActions: {
          CustomSemanticsAction(label: _markLabel(!soldOut)): confirmMark,
        },
        child: Card(
          margin: EdgeInsets.zero,
          clipBehavior: Clip.antiAlias,
          color: qty > 0 ? colors.primaryContainer : null,
          child: InkWell(
            onTap: block == null
                ? () => showErrors(context,
                    ref.read(cartProvider.notifier).addSingle(single, flavor))
                : null,
            onLongPress: maxQty > 0
                ? () => _typeQty(context, ref,
                    qty: qty, max: maxQty, soldOut: soldOut)
                : confirmMark,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Alasannya tidak ikut redup supaya tetap terbaca.
                  Expanded(
                    child: Opacity(
                      opacity: block == null ? 1 : 0.45,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              FlavorImage(
                                  color: flavor.color, size: _imageSize),
                              const SizedBox(width: 8),
                              Expanded(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  alignment: Alignment.centerRight,
                                  child: Text(formatRupiah(flavor.price)),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Flexible(
                            child: Text(flavor.name,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: text.titleMedium),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Text(block ?? (ownStock ? 'Sisa $left' : ''),
                            maxLines: 2, overflow: TextOverflow.ellipsis),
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
