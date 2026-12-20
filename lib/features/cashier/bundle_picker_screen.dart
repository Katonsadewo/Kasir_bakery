import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/format.dart';
import '../../core/navigation.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/qty_stepper.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../domain/cart.dart';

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
  late BundleSelection _selection;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Rasa yang sudah tidak dijual dibuang supaya penggantinya bisa dipilih.
    final onSale = {
      for (final s in widget.menu.singles)
        for (final f in s.flavors) f.id,
    };
    _selection = BundleSelection(
      needs: widget.bundle.needs,
      flavors: [
        for (final f in widget.line?.flavors ?? const <CartFlavor>[])
          if (onSale.contains(f.flavorId)) f,
      ],
    );
  }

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

  Widget _flavorRow(Product product, Flavor flavor, Availability stock) {
    final name = flavorLabel(product.name, flavor.name);
    final qty = _selection.qtyOf(flavor.id);
    final soldOut = stock.isSoldOut(flavor.id);
    final outOfStock = qty == 0 && _selection.leftOf(product.id, stock) == 0;
    final canAdd = !_busy &&
        _selection.canAdd(
            flavorId: flavor.id, productId: product.id, stock: stock);
    void add() => setState(() => _selection = _selection.add(
          flavorId: flavor.id,
          productId: product.id,
          name: name,
          stock: stock,
        ));

    return Row(
      children: [
        Expanded(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            title: Opacity(
              opacity: soldOut || outOfStock ? 0.45 : 1,
              child: Text(flavor.name),
            ),
            subtitle: soldOut ? const Text('Habis hari ini') : null,
            onTap: canAdd ? add : null,
          ),
        ),
        QtyStepper(
          name: name,
          qty: qty,
          onRemove: _busy || qty == 0
              ? null
              : () =>
                  setState(() => _selection = _selection.remove(flavor.id)),
          onAdd: canAdd ? add : null,
        ),
      ],
    );
  }

  /// Sisa stok induk jenis ini, sudah dikurangi pilihan di layar ini. Null
  /// bila tanpa hitungan stok.
  String? _leftLabel(String productId, Availability stock) {
    if (!stock.tracksStock(productId)) return null;
    final name = stock.levels[stock.stockItemOf[productId]]?.name ?? '';
    return 'Sisa stok $name ${_selection.leftOf(productId, stock)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stock = ref.watch(availabilityProvider(widget.line?.id));
    final price = formatRupiah(widget.bundle.product.price);

    return Scaffold(
      appBar: AppBar(title: Text(widget.bundle.product.name)),
      body: stock == null
          ? const Center(child: CircularProgressIndicator())
          : _body(theme, stock),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: _busy || !_selection.isComplete ? null : _save,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          child: Text(widget.line == null
              ? 'Tambah ke pesanan · $price'
              : 'Simpan perubahan'),
        ),
      ),
    );
  }

  Widget _body(ThemeData theme, Availability stock) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          children: [
            for (final item in widget.bundle.items) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: Text(item.name, style: theme.textTheme.titleLarge),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    '${_selection.countOf(item.productId)} dari ${item.qty}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: _selection.missingOf(item.productId) == 0
                          ? theme.colorScheme.primary
                          : theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
              if (_leftLabel(item.productId, stock) case final left?)
                Text(left),
              for (final single in widget.menu.singles
                  .where((s) => s.product.id == item.productId))
                for (final flavor in single.flavors)
                  _flavorRow(single.product, flavor, stock),
            ],
          ],
        ),
      ),
    );
  }
}
