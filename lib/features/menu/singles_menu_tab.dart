import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets/flavor_image.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../domain/flavor_shape.dart';
import 'add_menu_screen.dart';
import 'flavor_form_screen.dart';
import 'menu_widgets.dart';
import 'price_form_screens.dart';
import 'rename_screen.dart';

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
          FilledButton.icon(
            onPressed: () => openMenuForm(context, const AddMenuScreen()),
            style: AppButtons.secondLarge,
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
  return names.isEmpty
      ? ''
      : ' ${bundleNames(names)} yang memakainya juga tidak tampil.';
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
            _Header(
              title: category.name,
              style: Theme.of(context).textTheme.headlineSmall,
              more: canEdit
                  ? MenuMoreButton(
                      target: 'kategori ${category.name}',
                      actions: {
                        'Edit kategori': () => openMenuForm(
                            context, RenameScreen(category: item)),
                        _sellingLabel(category.isActive): () =>
                            _setActive(context, ref, !category.isActive),
                      },
                    )
                  : null,
            ),
            Text(category.stockItemId == null
                ? 'Tiap rasa punya stok sendiri'
                : 'Memakai stok ${category.name}'),
            if (!category.isActive)
              const MenuWarning(
                  'Berhenti dijual. Semua isinya ikut tidak dijual.'),
            if (canEdit)
              Align(
                alignment: Alignment.centerLeft,
                child: MenuAction(
                  'Tambah sub kategori',
                  target: 'di ${category.name}',
                  icon: Icons.add,
                  onPressed: () => openMenuForm(
                      context, AddMenuScreen(category: category)),
                ),
              ),
            for (final single in item.singles) ...[
              const Divider(height: 24),
              SubcategorySection(
                key: ValueKey(single.product.id),
                menu: menu,
                category: item,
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

String _sellingLabel(bool active) => active ? 'Berhenti jual' : 'Jual lagi';

/// Judul dengan tombol titik tiga di ujung kanan.
class _Header extends StatelessWidget {
  const _Header({required this.title, required this.style, this.more});

  final String title;
  final TextStyle? style;
  final Widget? more;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Expanded(child: Text(title, style: style)),
          if (more case final more?) more,
        ],
      );
}

/// Satu sub kategori dengan rasanya.
class SubcategorySection extends ConsumerWidget {
  const SubcategorySection({
    super.key,
    required this.menu,
    required this.category,
    required this.single,
    required this.canEdit,
  });

  final FullMenu menu;
  final CategoryMenu category;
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
    final name = single.fullName;
    changeSelling(
      context,
      ref,
      name: name,
      active: active,
      effect: '$name dan semua rasanya tidak tampil di kasir.'
          '${_bundleEffect(menu, [single])}',
      setActive: (menu, actor) => menu.setSubcategoryActive(
          actor: actor, subcategoryId: single.product.id, active: active),
    );
  }

  void _setFlavorActive(
      BuildContext context, WidgetRef ref, Flavor flavor, bool active) {
    final name = single.labelOf(flavor);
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
          ' Ini rasa terakhir, jadi ${single.fullName} juga tidak tampil.'
              '${_bundleEffect(menu, [single])}',
        ' Kalau hanya habis hari ini, pakai tanda Habis di Stok hari ini.',
      ].join(),
      setActive: (menu, actor) => menu.setFlavorActive(
          actor: actor, flavorId: flavor.id, active: active),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final product = single.product;
    final hidden = _hiddenReason;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Header(
          title: single.name,
          style: Theme.of(context).textTheme.titleLarge,
          more: canEdit
              ? MenuMoreButton(
                  target: 'sub kategori ${single.fullName}',
                  actions: {
                    'Semua harga': single.flavors.isEmpty
                        ? null
                        : () => openMenuForm(
                            context, AllPricesScreen(single: single)),
                    'Ubah nama': () => openMenuForm(context,
                        RenameScreen(category: category, single: single)),
                    _sellingLabel(product.isActive): () =>
                        _setActive(context, ref, !product.isActive),
                  },
                )
              : null,
        ),
        if (hidden != null) MenuWarning(hidden),
        if (canEdit)
          Align(
            alignment: Alignment.centerLeft,
            child: MenuAction(
              'Tambah rasa',
              target: single.fullName,
              icon: Icons.add,
              onPressed: () => openMenuForm(
                  context, FlavorFormScreen(subcategoryId: product.id)),
            ),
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
                    label: single.labelOf(flavor),
                    flavor: flavor,
                    shape: single.shape,
                    onEdit: canEdit
                        ? () => openMenuForm(
                            context,
                            FlavorFormScreen(
                                subcategoryId: product.id, flavor: flavor))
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
    required this.shape,
    required this.onEdit,
    required this.onSelling,
  });

  /// Nama lengkap untuk keterangan tombol.
  final String label;
  final Flavor flavor;
  final FlavorShape shape;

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
        child: FlavorImage(shape: shape, color: flavor.color, size: 36),
      ),
      title: Text(flavor.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(formatRupiah(flavor.price)),
          if (!flavor.isActive) const MenuWarning('Berhenti dijual'),
        ],
      ),
      trailing: onEdit == null || onSelling == null
          ? null
          : MenuMoreButton(
              target: label,
              actions: {
                'Ubah rasa': onEdit,
                _sellingLabel(flavor.isActive): () =>
                    onSelling(!flavor.isActive),
              },
            ),
    );
  }
}
