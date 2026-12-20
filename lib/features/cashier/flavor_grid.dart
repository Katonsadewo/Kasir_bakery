import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/flavor_image.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import 'cart_actions.dart';
import 'flavor_tile_layout.dart';
import 'qty_dialog.dart';

/// Isi satu tab satuan: grid kotak rasa, dikelompokkan per sub kategori.
class FlavorGrid extends StatelessWidget {
  const FlavorGrid({super.key, required this.tab});

  final MenuTab tab;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return LayoutBuilder(builder: (context, constraints) {
      final width = constraints.maxWidth - 32;
      // Tablet: gambar dan tulisan lebih besar.
      final large = width >= 560;
      return CustomScrollView(
        slivers: [
          for (final single in tab.singles) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              sliver: SliverToBoxAdapter(
                child: Semantics(
                  header: true,
                  child: Text(single.fullName, style: text.titleSmall),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: _grid(
                single,
                FlavorTileLayout.of(
                  context,
                  width: width,
                  target: large ? 150 : 100,
                  gap: large ? 12 : 8,
                  image: large ? 92 : 40,
                  space: large ? 10 : 5,
                  minHeight: large ? 216 : 106,
                  name: text.bodyLarge!
                      .copyWith(fontSize: large ? 18 : 14, height: 1.25),
                  small: text.labelSmall!
                      .copyWith(fontSize: large ? 16 : 13, height: 1.3),
                  names: [for (final f in single.flavors) f.name],
                  // Harga, dan sisa bila tiap rasa punya stok sendiri.
                  lines: single.category.stockItemId == null ? 2 : 1,
                ),
              ),
            ),
          ],
          const SliverPadding(padding: EdgeInsets.only(bottom: 12)),
        ],
      );
    });
  }

  Widget _grid(SingleWithFlavors single, FlavorTileLayout layout) =>
      SliverGrid.builder(
        gridDelegate: layout.grid,
        itemCount: single.flavors.length,
        itemBuilder: (_, i) => FlavorTile(
            single: single, flavor: single.flavors[i], layout: layout),
      );
}

/// Kotak satu rasa: ketuk = +1, tekan lama = ketik jumlah atau tandai habis.
class FlavorTile extends ConsumerWidget {
  const FlavorTile(
      {super.key,
      required this.single,
      required this.flavor,
      required this.layout});

  final SingleWithFlavors single;
  final Flavor flavor;
  final FlavorTileLayout layout;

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
        child: FlavorTileBox(
          layout: layout,
          image: FlavorImage(
              shape: single.shape, color: flavor.color, size: layout.image),
          name: flavor.name,
          qty: qty,
          enabled: block == null,
          onTap: block == null
              ? () => showErrors(context,
                  ref.read(cartProvider.notifier).addSingle(single, flavor))
              : null,
          onLongPress: maxQty > 0
              ? () => _typeQty(context, ref,
                  qty: qty, max: maxQty, soldOut: soldOut)
              : confirmMark,
          block: switch (BlockLabel.reasonOf(stock, flavor.id, left: left)) {
            null => null,
            final reason => BlockLabel(reason, semanticsLabel: block),
          },
          below: [
            Text(formatRupiah(flavor.price)),
            if (ownStock) LeftPill(left, selected: qty > 0),
          ],
        ),
      ),
    );
  }
}
