import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../domain/cart.dart';
import 'add_menu_screen.dart';
import 'flavor_form_screen.dart';
import 'flavor_image.dart';
import 'menu_widgets.dart';
import 'price_form_screens.dart';

/// Kategori, sub kategori, dan rasanya.
class SinglesMenuTab extends StatelessWidget {
  const SinglesMenuTab({super.key, required this.menu, required this.canEdit});

  final FullMenu menu;
  final bool canEdit;

  @override
  Widget build(BuildContext context) {
    return MenuList(
      children: [
        if (canEdit)
          FilledButton.tonalIcon(
            onPressed: () => openMenuForm(context, const AddMenuScreen()),
            style:
                FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            icon: const Icon(Icons.add),
            label: const Text('Tambah menu lain'),
          )
        else
          const Text('Hanya owner yang bisa mengubah menu dan harga.'),
        const SizedBox(height: 8),
        for (final category in menu.categories)
          _CategoryCard(
            key: ValueKey(category.category.id),
            menu: menu,
            item: category,
            canEdit: canEdit,
          ),
      ],
    );
  }
}

/// Akibat berhenti menjual [singles] pada paket; kosong bila tidak ada.
String _bundleEffect(FullMenu menu, Iterable<SingleWithFlavors> singles) {
  final names = [
    for (final bundle in menu.bundles)
      if (bundle.onSale &&
          singles.any((s) => bundle.needs.containsKey(s.product.id)))
        bundle.product.name,
  ];
  if (names.isEmpty) return '';
  return names.length > 3
      ? ' ${names.length} paket yang memakainya juga tidak tampil.'
      : ' Paket yang ikut tidak tampil: ${names.join(', ')}.';
}

class _CategoryCard extends ConsumerWidget {
  const _CategoryCard({
    super.key,
    required this.menu,
    required this.item,
    required this.canEdit,
  });

  final FullMenu menu;
  final CategoryMenu item;
  final bool canEdit;

  void _setActive(BuildContext context, WidgetRef ref, bool active) {
    final Category(:id, :name) = item.category;
    changeSelling(
      context,
      ref,
      name: name,
      active: active,
      effect: 'Kategori $name dan semua isinya tidak tampil di kasir.'
          '${_bundleEffect(menu, item.singles)}',
      setActive: (menu, actor) => menu.setCategoryActive(
          actor: actor, categoryId: id, active: active),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final category = item.category;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(category.name,
                style: Theme.of(context).textTheme.headlineSmall),
            Text(category.stockItemId == null
                ? 'Tanpa hitungan stok'
                : 'Memakai stok ${category.name}'),
            if (!category.isActive)
              const MenuWarning(
                  'Berhenti dijual. Semua isinya ikut tidak dijual.'),
            if (canEdit)
              Wrap(
                children: [
                  MenuAction(
                    'Tambah sub kategori',
                    target: 'di ${category.name}',
                    icon: Icons.add,
                    onPressed: () => openMenuForm(
                        context, AddMenuScreen(category: category)),
                  ),
                  _SellingAction(
                    target: category.name,
                    active: category.isActive,
                    onChanged: (active) => _setActive(context, ref, active),
                  ),
                ],
              ),
            for (final single in item.singles) ...[
              const Divider(height: 24),
              SubcategorySection(
                key: ValueKey(single.product.id),
                menu: menu,
                single: single,
                canEdit: canEdit,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SellingAction extends StatelessWidget {
  const _SellingAction({
    required this.target,
    required this.active,
    required this.onChanged,
  });

  final String target;
  final bool active;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => MenuAction(
        active ? 'Berhenti jual' : 'Jual lagi',
        target: target,
        icon: active ? Icons.block : Icons.replay,
        onPressed: () => onChanged(!active),
      );
}

/// Satu sub kategori dengan harga dan rasanya.
class SubcategorySection extends ConsumerWidget {
  const SubcategorySection({
    super.key,
    required this.menu,
    required this.single,
    required this.canEdit,
  });

  final FullMenu menu;
  final SingleWithFlavors single;
  final bool canEdit;

  /// Alasan sub kategori ini tidak tampil di kasir; null bila tampil.
  String? get _hiddenReason {
    final SingleWithFlavors(:product, :category, :flavors) = single;
    if (single.onSale) return null;
    if (!product.isActive) {
      return 'Berhenti dijual. Semua rasanya ikut tidak dijual.';
    }
    if (!category.isActive) {
      return 'Tidak dijual karena kategori ${category.name} berhenti dijual';
    }
    return flavors.isEmpty
        ? 'Belum tampil di kasir: tambah rasa dulu'
        : 'Tidak tampil di kasir: semua rasanya berhenti dijual';
  }

  void _setActive(BuildContext context, WidgetRef ref, bool active) {
    final Product(:id, :name) = single.product;
    changeSelling(
      context,
      ref,
      name: name,
      active: active,
      effect: '$name dan semua rasanya tidak tampil di kasir.'
          '${_bundleEffect(menu, [single])}',
      setActive: (menu, actor) => menu.setSubcategoryActive(
          actor: actor, subcategoryId: id, active: active),
    );
  }

  void _setFlavorActive(
      BuildContext context, WidgetRef ref, Flavor flavor, bool active) {
    final name = flavorLabel(single.product.name, flavor.name);
    final isLast =
        single.flavors.every((f) => f.id == flavor.id || !f.isActive);
    changeSelling(
      context,
      ref,
      name: name,
      active: active,
      effect: [
        '$name tidak tampil di kasir sampai dijual lagi.',
        if (isLast)
          ' Ini rasa terakhir, jadi ${single.product.name} juga tidak tampil.'
              '${_bundleEffect(menu, [single])}',
        ' Kalau hanya habis hari ini, pakai tanda Habis di Stok hari ini.',
      ].join(),
      setActive: (menu, actor) => menu.setFlavorActive(
          actor: actor, flavorId: flavor.id, active: active),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final product = single.product;
    final hidden = _hiddenReason;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          children: [
            Text(single.name, style: text.titleLarge),
            Text('${formatRupiah(product.price)} / pcs',
                style: text.titleMedium),
          ],
        ),
        if (hidden != null) MenuWarning(hidden),
        if (canEdit)
          Wrap(
            children: [
              MenuAction(
                'Ubah harga',
                target: product.name,
                icon: Icons.edit_outlined,
                onPressed: () => openMenuForm(
                    context, SubcategoryPriceScreen(product: product)),
              ),
              MenuAction(
                'Tambah rasa',
                target: product.name,
                icon: Icons.add,
                onPressed: () => openMenuForm(
                    context, FlavorFormScreen(subcategory: product)),
              ),
              _SellingAction(
                target: product.name,
                active: product.isActive,
                onChanged: (active) => _setActive(context, ref, active),
              ),
            ],
          ),
        const SizedBox(height: 4),
        LayoutBuilder(builder: (context, constraints) {
          final minWidth = MediaQuery.textScalerOf(context).scale(240);
          final columns = (constraints.maxWidth ~/ minWidth).clamp(1, 3);
          return Wrap(
            children: [
              for (final flavor in single.flavors)
                SizedBox(
                  key: ValueKey(flavor.id),
                  width: constraints.maxWidth / columns,
                  child: _FlavorRow(
                    label: flavorLabel(product.name, flavor.name),
                    flavor: flavor,
                    onEdit: canEdit
                        ? () => openMenuForm(
                            context,
                            FlavorFormScreen(
                                subcategory: product, flavor: flavor))
                        : null,
                    onSelling: canEdit
                        ? (active) =>
                            _setFlavorActive(context, ref, flavor, active)
                        : null,
                  ),
                ),
            ],
          );
        }),
      ],
    );
  }
}

class _FlavorRow extends StatelessWidget {
  const _FlavorRow({
    required this.label,
    required this.flavor,
    required this.onEdit,
    required this.onSelling,
  });

  /// Nama lengkap untuk keterangan tombol.
  final String label;
  final Flavor flavor;

  /// Null bila pengguna hanya boleh melihat.
  final VoidCallback? onEdit;
  final ValueChanged<bool>? onSelling;

  @override
  Widget build(BuildContext context) {
    final onEdit = this.onEdit;
    final onSelling = this.onSelling;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Opacity(
        opacity: flavor.isActive ? 1 : 0.45,
        child: FlavorImage(color: flavor.color),
      ),
      title: Text(flavor.name),
      subtitle: flavor.isActive ? null : const MenuWarning('Berhenti dijual'),
      trailing: onEdit == null || onSelling == null
          ? null
          : PopupMenuButton<VoidCallback>(
              tooltip: 'Atur $label',
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                    value: onEdit, child: const Text('Ubah nama dan warna')),
                PopupMenuItem(
                  value: () => onSelling(!flavor.isActive),
                  child: Text(flavor.isActive ? 'Berhenti jual' : 'Jual lagi'),
                ),
              ],
            ),
    );
  }
}
