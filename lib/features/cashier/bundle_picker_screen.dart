import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/format.dart';
import '../../core/navigation.dart';
import '../../core/theme.dart';
import '../../core/widgets/app_header.dart';
import '../../core/widgets/bottom_action.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/flavor_image.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../domain/cart.dart';
import 'bundle_box.dart';
import 'bundle_tab.dart';
import 'flavor_tile_layout.dart';

/// Memilih rasa isi paket: baris baru, atau mengubah baris [line].
class BundlePickerScreen extends ConsumerStatefulWidget {
  const BundlePickerScreen(
      {super.key, required this.menu, required this.bundle, this.line});

  final MenuData menu;
  final BundleWithItems bundle;
  final CartLine? line;

  @override
  ConsumerState<BundlePickerScreen> createState() => _BundlePickerScreenState();
}

class _BundlePickerScreenState extends ConsumerState<BundlePickerScreen> {
  late BundleSelection _selection = widget.bundle.selectionFrom(widget.line);
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await ref.read(cartProvider.notifier).saveBundle(
          widget.bundle.product, _selection,
          lineId: widget.line?.id);
      if (mounted) popIfCurrent(context);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, messageOf(e));
    }
  }

  List<SingleWithFlavors> _singlesOf(BundleItemInfo item) => [
        for (final single in widget.menu.singles)
          if (single.product.id == item.productId) single,
      ];

  List<BundleSlot> get _slots => [
        for (final item in widget.bundle.items)
          for (final single in _singlesOf(item)) ...[
            for (final flavor in single.flavors)
              for (var i = 0; i < _selection.qtyOf(flavor.id); i++)
                (
                  kind: single.name,
                  name: single.labelOf(flavor),
                  shape: single.shape,
                  color: flavor.color,
                  onRemove: _busy
                      ? null
                      : () => setState(
                          () => _selection = _selection.remove(flavor.id)),
                ),
            for (var i = 0; i < _selection.missingOf(item.productId); i++)
              (
                kind: single.name,
                name: null,
                shape: single.shape,
                color: 0,
                onRemove: null,
              ),
          ],
      ];

  Widget _tile(SingleWithFlavors single, Flavor flavor, Availability stock,
      FlavorTileLayout layout) {
    final productId = single.product.id;
    final name = single.labelOf(flavor);
    final qty = _selection.qtyOf(flavor.id);
    final isFull = _selection.missingOf(productId) <= 0;
    final left = _selection.leftOf(flavor.id, stock);
    final reason = BlockLabel.reasonOf(stock, flavor.id, left: left);
    final canAdd = !_busy &&
        _selection.canAdd(
            flavorId: flavor.id, productId: productId, stock: stock);
    final ownStock = stock.levelOf(flavor.id)?.isShared == false;

    return Semantics(
      container: true,
      button: true,
      enabled: canAdd,
      label: [
        'Tambah $name',
        if (qty > 0) '$qty dipilih',
        if (reason != null) reason else if (isFull) 'isi ${single.name} sudah lengkap',
        if (ownStock) 'sisa $left',
      ].join(', '),
      onTap: canAdd ? () => _add(productId, flavor, name, stock) : null,
      excludeSemantics: true,
      child: Tooltip(
        message: 'Tambah $name',
        child: FlavorTileBox(
          layout: layout,
          image: FlavorImage(
              shape: single.shape, color: flavor.color, size: layout.image),
          name: flavor.name,
          qty: qty,
          // Pilihan di jenis yang sudah lengkap tidak ikut pudar.
          enabled: canAdd || (qty > 0 && reason == null),
          onTap: canAdd ? () => _add(productId, flavor, name, stock) : null,
          // Bila jenisnya sudah lengkap, alasannya ada di judul kelompok.
          block: reason == null || (isFull && !stock.isSoldOut(flavor.id))
              ? null
              : BlockLabel(reason),
          below: [if (ownStock) LeftPill(left, selected: qty > 0)],
        ),
      ),
    );
  }

  void _add(String productId, Flavor flavor, String name, Availability stock) =>
      setState(() => _selection = _selection.add(
            flavorId: flavor.id,
            productId: productId,
            name: name,
            stock: stock,
          ));

  /// Stok yang dipakai bersama cukup ditulis sekali per jenis, sudah dikurangi
  /// pilihan di layar ini. Null bila tiap rasa punya stok sendiri.
  String? _sharedStock(SingleWithFlavors single, Availability stock) {
    final flavorId = single.flavors.first.id;
    final level = stock.levelOf(flavorId);
    if (level == null || !level.isShared) return null;
    return 'Sisa stok ${level.name} ${_selection.leftOf(flavorId, stock)}';
  }

  @override
  Widget build(BuildContext context) {
    final stock = ref.watch(availabilityProvider(widget.line?.id));
    final price = formatRupiah(widget.bundle.price);
    final missing = widget.bundle.items
        .fold(0, (sum, i) => sum + _selection.missingOf(i.productId));

    return Scaffold(
      appBar: AppHeader(
        title: widget.bundle.product.name,
        subtitle: '${bundleContents(widget.menu, widget.bundle)}, $price',
      ),
      body: stock == null
          ? const Center(child: CircularProgressIndicator())
          : SafeArea(
              bottom: false,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: LayoutBuilder(
                      builder: (context, box) => _body(box.biggest, stock)),
                ),
              ),
            ),
      bottomNavigationBar: BottomAction(
        label: missing > 0
            ? 'Pilih $missing lagi'
            : widget.line == null
                ? 'Tambah ke pesanan · $price'
                : 'Simpan perubahan',
        onPressed: _busy || !_selection.isComplete ? null : _save,
      ),
    );
  }

  Widget _body(Size size, Availability stock) {
    final text = Theme.of(context).textTheme;
    final slots = _slots;
    final box = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: BundleBox(slots: slots),
    );
    // Di layar pendek kotaknya ikut tergulir, supaya rasanya tetap terlihat.
    final pinned = size.height >=
        BundleBox.heightOf(slots.length, MediaQuery.textScalerOf(context)) +
            200;
    final singles = [for (final i in widget.bundle.items) ..._singlesOf(i)];
    final layout = FlavorTileLayout.of(
      context,
      width: size.width - 32,
      target: 78,
      gap: 6,
      image: 40,
      space: 5,
      minHeight: 92,
      name: text.labelSmall!.copyWith(fontWeight: FontWeight.w600, height: 1.2),
      small: text.labelSmall!,
      names: [
        for (final single in singles)
          for (final flavor in single.flavors) flavor.name,
      ],
      lines: singles.any((s) => s.category.stockItemId == null) ? 1 : 0,
    );

    return Column(
      children: [
        if (pinned) box,
        Expanded(
          child: CustomScrollView(
            slivers: [
              if (!pinned) SliverToBoxAdapter(child: box),
              for (final item in widget.bundle.items)
                for (final single in _singlesOf(item)) ...[
                  SliverToBoxAdapter(
                    child: _KindHeader(
                      title: single.fullName,
                      count: _selection.countOf(item.productId),
                      need: item.qty,
                      note: _sharedStock(single, stock),
                    ),
                  ),
                  SliverPadding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    sliver: SliverGrid.builder(
                      gridDelegate: layout.grid,
                      itemCount: single.flavors.length,
                      itemBuilder: (_, i) =>
                          _tile(single, single.flavors[i], stock, layout),
                    ),
                  ),
                ],
              const SliverPadding(padding: EdgeInsets.only(bottom: 12)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Judul satu jenis dengan jumlah yang sudah dipilih.
class _KindHeader extends StatelessWidget {
  const _KindHeader({
    required this.title,
    required this.count,
    required this.need,
    required this.note,
  });

  final String title;
  final int count;
  final int need;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final isFull = count >= need;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(title, style: text.titleSmall),
              Text(
                '${isFull ? 'Lengkap, ' : ''}$count dari $need',
                style: text.labelMedium?.copyWith(
                    color: isFull ? AppColors.okInk : AppColors.berry),
              ),
            ],
          ),
          if (note case final note?)
            Text(note,
                style: text.bodySmall?.copyWith(color: AppColors.muted)),
        ],
      ),
    );
  }
}
