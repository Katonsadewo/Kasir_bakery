import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/widgets/info_card.dart';
import '../../core/widgets/money_field.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import 'menu_form.dart';
import 'menu_widgets.dart';

/// Terisi [price] dan terpilih semua, supaya angka baru langsung
/// menggantikannya. Kosong bila null.
TextEditingController priceInput(int? price) {
  final text = price == null ? '' : formatThousands(price);
  return TextEditingController.fromValue(TextEditingValue(
    text: text,
    selection: TextSelection(baseOffset: 0, extentOffset: text.length),
  ));
}

/// Mengisi satu harga untuk semua rasa di [single], yang sudah punya rasa.
class AllPricesScreen extends StatefulWidget {
  const AllPricesScreen({super.key, required this.single});

  final SingleWithFlavors single;

  @override
  State<AllPricesScreen> createState() => _AllPricesScreenState();
}

class _AllPricesScreenState extends State<AllPricesScreen> {
  /// Semua harga sekarang, termasuk rasa yang berhenti dijual.
  late final _current = {for (final f in widget.single.flavors) f.price}
      .toList()
    ..sort();
  late int? _price = _current.length == 1 ? _current.single : null;
  late final _input = priceInput(_price);

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _save(MenuRepository menu, User actor) async {
    final changed = await menu.setAllFlavorPrices(
        actor: actor,
        subcategoryId: widget.single.product.id,
        price: _price!);
    if (!mounted) return;
    final price = formatRupiah(_price!);
    closeMenuForm(
        context,
        changed == 0
            ? 'Semua rasa memang sudah $price.'
            : 'Harga $changed rasa menjadi $price. Harga paket tidak berubah.');
  }

  @override
  Widget build(BuildContext context) {
    final single = widget.single;
    final ranged = _current.length > 1;
    return MenuForm(
      title: 'Semua harga',
      missing: missingPrice(_price),
      onSave: _save,
      children: [
        Text(single.fullName, style: Theme.of(context).textTheme.titleLarge),
        Text(ranged
            ? 'Harga sekarang ${formatRupiah(_current.first)} sampai '
                '${formatRupiah(_current.last)}'
            : 'Harga sekarang ${formatRupiah(_current.single)}'),
        const SizedBox(height: 16),
        MoneyField(
          label: 'Harga baru per pcs',
          controller: _input,
          onChanged: (price) => setState(() => _price = price),
        ),
        const SizedBox(height: 16),
        InfoCard([
          'Berlaku untuk semua ${single.flavors.length} rasa, termasuk yang '
              'berhenti dijual.',
          if (ranged) 'Harga yang sekarang berbeda-beda akan diganti semua.',
          'Harga paket tidak ikut berubah; ubah sendiri di tab Paket.',
        ].join(' ')),
      ],
    );
  }
}

/// Mengubah harga satu paket, sambil membandingkannya dengan beli satuan.
class BundlePriceScreen extends ConsumerStatefulWidget {
  const BundlePriceScreen({super.key, required this.bundle});

  final BundleWithItems bundle;

  @override
  ConsumerState<BundlePriceScreen> createState() => _BundlePriceScreenState();
}

class _BundlePriceScreenState extends ConsumerState<BundlePriceScreen> {
  late final _input = priceInput(widget.bundle.price);
  late int? _price = widget.bundle.price;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _save(MenuRepository menu, User actor) async {
    final Product(:id, :name) = widget.bundle.product;
    await menu.setBundlePrice(actor: actor, bundleId: id, price: _price!);
    if (mounted) {
      closeMenuForm(context, 'Harga $name ${formatRupiah(_price!)}.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bundle = widget.bundle;
    final text = Theme.of(context).textTheme;
    final missing = missingPrice(_price);
    return MenuForm(
      title: 'Ubah harga paket',
      missing: missing,
      onSave: _save,
      children: [
        Text(bundle.product.name, style: text.titleLarge),
        Text(bundleContents(bundle)),
        const SizedBox(height: 4),
        Text('Harga sekarang ${formatRupiah(bundle.price)}'),
        const SizedBox(height: 16),
        MoneyField(
          label: 'Harga paket baru',
          controller: _input,
          // Perbandingannya ikut terlihat di atas keyboard.
          scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
          onChanged: (price) => setState(() => _price = price),
        ),
        const SizedBox(height: 16),
        BundleDealLabel(bundle.priceCheck(_price), showDeal: missing == null),
      ],
    );
  }
}

/// Isi paket, misal "3 Donat Klasik + 3 Donat Topping".
String bundleContents(BundleWithItems bundle) =>
    [for (final i in bundle.items) '${i.qty} ${i.name}'].join(' + ');

/// Harga beli satuan dan selisihnya; berupa peringatan bila paketnya lebih
/// mahal.
class BundleDealLabel extends StatelessWidget {
  const BundleDealLabel(this.check, {super.key, this.showDeal = true});

  final BundlePriceCheck check;

  /// Salah selama harga yang diketik belum bisa dibandingkan.
  final bool showDeal;

  @override
  Widget build(BuildContext context) {
    final label = showDeal ? check.label : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text(check.singlesLabel),
        if (label != null)
          check.isWarning
              ? MenuWarning(label, icon: Icons.warning_amber)
              : Text(label),
      ],
    );
  }
}
