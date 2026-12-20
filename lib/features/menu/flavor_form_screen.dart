import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/widgets/flavor_image.dart';
import '../../core/widgets/info_card.dart';
import '../../core/widgets/money_field.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../domain/flavor_shape.dart';
import 'menu_form.dart';
import 'menu_widgets.dart';
import 'price_form_screens.dart';
import 'subcategory_picker.dart';

/// Menambah rasa di sub kategori [subcategoryId], atau mengubah [flavor]
/// termasuk memindahkannya ke sub kategori lain.
class FlavorFormScreen extends ConsumerStatefulWidget {
  const FlavorFormScreen({
    super.key,
    required this.subcategoryId,
    this.flavor,
    this.isFirst = false,
  });

  final String subcategoryId;
  final Flavor? flavor;

  /// Sub kategorinya baru saja ditambah dan belum punya rasa.
  final bool isFirst;

  @override
  ConsumerState<FlavorFormScreen> createState() => _FlavorFormScreenState();
}

class _FlavorFormScreenState extends ConsumerState<FlavorFormScreen> {
  late final _name = TextEditingController(text: widget.flavor?.name);
  late final _priceText = priceInput(widget.flavor?.price);
  late int? _price = widget.flavor?.price;
  late int _color = widget.flavor?.color ?? defaultFlavorColor;
  late String _subcategoryId = widget.subcategoryId;

  @override
  void dispose() {
    _name.dispose();
    _priceText.dispose();
    super.dispose();
  }

  SingleWithFlavors? _singleIn(FullMenu? menu) => menu?.singles
      .where((s) => s.product.id == _subcategoryId)
      .firstOrNull;

  Future<void> _save(MenuRepository menu, User actor) async {
    // Stok menu lain mulai dari 0, jadi rasanya belum bisa dijual.
    final ownStock = _singleIn(ref.read(fullMenuProvider).valueOrNull)
            ?.category
            .stockItemId ==
        null;
    final name = _name.text;
    final flavor = widget.flavor;
    if (flavor == null) {
      await menu.addFlavor(
          actor: actor,
          subcategoryId: _subcategoryId,
          name: name,
          price: _price!,
          color: _color);
    } else {
      await menu.updateFlavor(
          actor: actor,
          flavorId: flavor.id,
          subcategoryId: _subcategoryId,
          name: name,
          price: _price!,
          color: _color);
    }
    if (mounted) {
      final clean = cleanName(name);
      closeMenuForm(
          context,
          flavor != null
              ? '$clean tersimpan.'
              : ownStock
                  ? '$clean ditambahkan. Isi produksinya di Stok hari ini '
                      'supaya bisa dijual.'
                  : '$clean ditambahkan.');
    }
  }

  Future<void> _pickSubcategory(FullMenu menu) async {
    final id =
        await askSubcategory(context, menu: menu, selectedId: _subcategoryId);
    if (id != null && mounted) setState(() => _subcategoryId = id);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final flavor = widget.flavor;
    final menu = ref.watch(fullMenuProvider).valueOrNull;
    // Null sesaat bila sub kategorinya baru saja ditambah.
    final single = _singleIn(menu);
    final levels = ref.watch(todayStockProvider).valueOrNull;
    final move = flavor == null || levels == null
        ? null
        : menu?.moveOf(
            flavorId: flavor.id, toId: _subcategoryId, levels: levels);
    final name = cleanName(_name.text);
    final colorName =
        flavorPalette.where((c) => c.argb == _color).firstOrNull?.name;
    return MenuForm(
      title: flavor == null ? 'Tambah rasa' : 'Ubah rasa',
      missing: name.isEmpty ? 'Isi nama rasanya dulu.' : missingPrice(_price),
      onSave: _save,
      children: [
        if (widget.isFirst)
          InfoCard(
            'Tambah rasa pertamanya supaya tampil di kasir.',
            title: '${single?.fullName ?? 'Menu'} tersimpan',
          )
        else if (flavor == null)
          Text(single?.fullName ?? '', style: text.titleLarge),
        const SizedBox(height: 16),
        MenuNameField(
          controller: _name,
          label: 'Nama rasa',
          helperText: flavor == null
              ? null
              : 'Transaksi lama tetap memakai nama dan harga lama.',
          autofocus: flavor == null,
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 16),
        MoneyField(
          label: 'Harga per pcs',
          controller: _priceText,
          helperText:
              flavor == null ? null : 'Harga paket tidak ikut berubah.',
          autofocus: false,
          onChanged: (price) => setState(() => _price = price),
        ),
        if (flavor != null && menu != null && single != null) ...[
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => _pickSubcategory(menu),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(60),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
            iconAlignment: IconAlignment.end,
            icon: const Icon(Icons.arrow_drop_down),
            label: Text('Sub kategori: ${single.fullName}'),
          ),
        ],
        if (move != null) ...[
          const SizedBox(height: 8),
          _MoveNote(move),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            FlavorImage(
                shape: single?.shape ?? FlavorShape.other,
                color: _color,
                size: 72),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (name.isNotEmpty)
                    Text(single?.labelOfName(name) ?? name,
                        style: text.titleMedium),
                  Text('Warna gambar: ${colorName ?? 'lain'}'),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            for (final color in flavorPalette)
              _ColorOption(
                name: color.name,
                color: Color(color.argb),
                selected: color.argb == _color,
                onTap: () => setState(() => _color = color.argb),
              ),
          ],
        ),
      ],
    );
  }
}

/// Akibat memindahkan rasa, tampil sebelum disimpan.
class _MoveNote extends StatelessWidget {
  const _MoveNote(this.move);

  final FlavorMove move;

  @override
  Widget build(BuildContext context) {
    final FlavorMove(:from, :to, :stockNote, :hiddenBundles) = move;
    return InfoCard(
      [
        if (stockNote != null) stockNote,
        if (hiddenBundles.isNotEmpty)
          'Ini rasa terakhir di ${from.fullName}, jadi '
              '${bundleNames(hiddenBundles)} tidak tampil lagi di kasir.',
        if (isStopped(to))
          '${to.fullName} sedang berhenti dijual, jadi rasa ini juga tidak '
              'dijual.',
        'Struk dan laporan lama tetap memakai nama lama.',
      ].join('\n'),
      title: 'Pindah dari ${from.fullName} ke ${to.fullName}',
    );
  }
}

/// Satu pilihan warna; yang terpilih bercentang.
class _ColorOption extends StatelessWidget {
  const _ColorOption({
    required this.name,
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark =
        ThemeData.estimateBrightnessForColor(color) == Brightness.dark;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        label: name,
        child: Tooltip(
          message: name,
          excludeFromSemantics: true,
          child: InkResponse(
            onTap: onTap,
            radius: 28,
            child: Container(
              width: 48,
              height: 48,
              margin: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: color,
                border: Border.all(
                  color: selected ? colors.primary : colors.outline,
                  width: selected ? 4 : 1,
                ),
              ),
              child: selected
                  ? Icon(Icons.check,
                      color: isDark ? AppColors.surface : AppColors.ink)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
