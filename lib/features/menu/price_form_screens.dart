import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/widgets/info_card.dart';
import '../../core/widgets/money_field.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import 'menu_form.dart';
import 'menu_widgets.dart';

/// Terisi harga lama dan terpilih semua, supaya angka baru langsung
/// menggantikannya.
TextEditingController _priceInput(Product product) {
  final text = formatThousands(product.price);
  return TextEditingController.fromValue(TextEditingValue(
    text: text,
    selection: TextSelection(baseOffset: 0, extentOffset: text.length),
  ));
}

/// Mengubah harga per pcs satu sub kategori.
class SubcategoryPriceScreen extends StatefulWidget {
  const SubcategoryPriceScreen({super.key, required this.product});

  final Product product;

  @override
  State<SubcategoryPriceScreen> createState() => _SubcategoryPriceScreenState();
}

class _SubcategoryPriceScreenState extends State<SubcategoryPriceScreen> {
  late final _input = _priceInput(widget.product);
  late int? _price = widget.product.price;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _save(MenuRepository menu, User actor) async {
    final Product(:id, :name) = widget.product;
    await menu.setSubcategoryPrice(
        actor: actor, subcategoryId: id, price: _price!);
    if (mounted) {
      closeMenuForm(context,
          'Harga $name ${formatRupiah(_price!)}. Harga paket tidak berubah.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final product = widget.product;
    return MenuForm(
      title: 'Ubah harga',
      missing: missingPrice(_price),
      onSave: _save,
      children: [
        Text(product.name, style: Theme.of(context).textTheme.titleLarge),
        Text('Harga sekarang ${formatRupiah(product.price)} / pcs'),
        const SizedBox(height: 16),
        MoneyField(
          label: 'Harga baru per pcs',
          controller: _input,
          onChanged: (price) => setState(() => _price = price),
        ),
        const SizedBox(height: 16),
        const InfoCard('Harga paket tidak ikut berubah. Kalau perlu, ubah '
            'sendiri di tab Paket.'),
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
  late final _input = _priceInput(widget.bundle.product);
  late int? _price = widget.bundle.product.price;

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
        Text('Harga sekarang ${formatRupiah(bundle.product.price)}'),
        Text('Total beli satuan ${formatRupiah(bundle.singlesTotal)}',
            style: text.titleMedium),
        const SizedBox(height: 16),
        MoneyField(
          label: 'Harga paket baru',
          controller: _input,
          // Perbandingannya ikut terlihat di atas keyboard.
          scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
          onChanged: (price) => setState(() => _price = price),
        ),
        const SizedBox(height: 16),
        if (missing == null) BundleDealLabel(bundle.priceCheck(_price)),
      ],
    );
  }
}

/// Isi paket, misal "3 Donat Klasik + 3 Donat Topping".
String bundleContents(BundleWithItems bundle) =>
    [for (final i in bundle.items) '${i.qty} ${i.name}'].join(' + ');

/// Harga paket dibanding beli satuan; berupa peringatan bila lebih mahal.
class BundleDealLabel extends StatelessWidget {
  const BundleDealLabel(this.check, {super.key});

  final BundlePriceCheck check;

  @override
  Widget build(BuildContext context) => check.isWarning
      ? MenuWarning('${check.label} dari beli satuan',
          icon: Icons.warning_amber)
      : Text(check.label);
}
