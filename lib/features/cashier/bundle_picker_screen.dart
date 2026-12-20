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

  /// Stoknya dipakai bersama, jadi sisanya cukup ditulis sekali per jenis.
  bool _isShared(Flavor flavor, Availability stock) =>
      stock.levelOf(flavor.id)?.isShared ?? false;

  /// Sudah dikurangi pilihan di layar ini.
  Widget _sharedStock(Flavor flavor, Availability stock) =>
      Text('Sisa stok ${stock.levelOf(flavor.id)!.name} '
          '${_selection.leftOf(flavor.id, stock)}');

  Widget _flavorRow(SingleWithFlavors single, Flavor flavor, Availability stock) {
    final productId = single.product.id;
    final name = single.labelOf(flavor);
    final qty = _selection.qtyOf(flavor.id);
    final soldOut = stock.isSoldOut(flavor.id);
    final left = _selection.leftOf(flavor.id, stock);
    final outOfStock = qty == 0 && left == 0;
    final canAdd = !_busy &&
        _selection.canAdd(
            flavorId: flavor.id, productId: productId, stock: stock);
    void add() => setState(() => _selection = _selection.add(
          flavorId: flavor.id,
          productId: productId,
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
            subtitle: soldOut
                ? const Text('Habis hari ini')
                : _isShared(flavor, stock)
                    ? null
                    : Text('Sisa $left'),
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stock = ref.watch(availabilityProvider(widget.line?.id));
    final price = formatRupiah(widget.bundle.price);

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
              for (final single in widget.menu.singles
                  .where((s) => s.product.id == item.productId)) ...[
                if (_isShared(single.flavors.first, stock))
                  _sharedStock(single.flavors.first, stock),
                for (final flavor in single.flavors)
                  _flavorRow(single, flavor, stock),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
