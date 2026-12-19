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

  Widget _flavorRow(Product product, Flavor flavor, int available) {
    final name = flavorLabel(product.name, flavor.name);
    final qty = _selection.qtyOf(flavor.id);
    final canAdd = !_busy &&
        _selection.canAdd(
            flavorId: flavor.id, productId: product.id, available: available);
    final left = available - qty;
    void add() => setState(() => _selection = _selection.add(
          flavorId: flavor.id,
          productId: product.id,
          name: name,
          available: available,
        ));

    return Opacity(
      opacity: available > 0 || qty > 0 ? 1 : 0.45,
      child: Row(
        children: [
          Expanded(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(flavor.name),
              subtitle: Text(available <= 0
                  ? 'Habis'
                  : 'Sisa ${left < 0 ? 0 : left}'),
              onTap: canAdd ? add : null,
            ),
          ),
          QtyStepper(
            name: name,
            qty: qty,
            onRemove: _busy || qty == 0
                ? null
                : () => setState(
                    () => _selection = _selection.remove(flavor.id)),
            onAdd: canAdd ? add : null,
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final remaining = ref.watch(remainingStockProvider(widget.line?.id));
    final price = formatRupiah(widget.bundle.product.price);

    return Scaffold(
      appBar: AppBar(title: Text(widget.bundle.product.name)),
      body: Center(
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
                    .where((s) => s.product.id == item.productId))
                  for (final flavor in single.flavors)
                    _flavorRow(
                        single.product, flavor, remaining[flavor.id] ?? 0),
              ],
            ],
          ),
        ),
      ),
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
}
