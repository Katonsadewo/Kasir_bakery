import 'package:material_ui/material_ui.dart';

import '../../core/widgets/info_card.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../domain/cart.dart';
import 'flavor_image.dart';
import 'menu_form.dart';

/// Menambah rasa di [subcategory], atau mengubah [flavor].
class FlavorFormScreen extends StatefulWidget {
  const FlavorFormScreen({
    super.key,
    required this.subcategory,
    this.flavor,
    this.isFirst = false,
  });

  final Product subcategory;
  final Flavor? flavor;

  /// Sub kategorinya baru saja ditambah dan belum punya rasa.
  final bool isFirst;

  @override
  State<FlavorFormScreen> createState() => _FlavorFormScreenState();
}

class _FlavorFormScreenState extends State<FlavorFormScreen> {
  late final _name = TextEditingController(text: widget.flavor?.name);
  late int _color = widget.flavor?.color ?? defaultFlavorColor;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save(MenuRepository menu, User actor) async {
    final name = _name.text;
    final flavor = widget.flavor;
    if (flavor == null) {
      await menu.addFlavor(
          actor: actor,
          subcategoryId: widget.subcategory.id,
          name: name,
          color: _color);
    } else {
      await menu.updateFlavor(
          actor: actor, flavorId: flavor.id, name: name, color: _color);
    }
    if (mounted) {
      closeMenuForm(context,
          '${cleanName(name)} ${flavor == null ? 'ditambahkan' : 'tersimpan'}.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final subcategory = widget.subcategory;
    final name = cleanName(_name.text);
    final colorName =
        flavorPalette.where((c) => c.argb == _color).firstOrNull?.name;
    return MenuForm(
      title: widget.flavor == null ? 'Tambah rasa' : 'Ubah rasa',
      missing: name.isEmpty ? 'Isi nama rasanya dulu.' : null,
      onSave: _save,
      children: [
        if (widget.isFirst)
          InfoCard(
            'Tambah rasa pertamanya supaya tampil di kasir.',
            title: '${subcategory.name} tersimpan',
          )
        else
          Text(subcategory.name, style: text.titleLarge),
        const SizedBox(height: 16),
        MenuNameField(
          controller: _name,
          label: 'Nama rasa',
          helperText: widget.flavor == null
              ? null
              : 'Transaksi lama tetap memakai nama lama.',
          autofocus: widget.flavor == null,
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            FlavorImage(color: _color, size: 72),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (name.isNotEmpty)
                    Text(flavorLabel(subcategory.name, name),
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
                  ? Icon(Icons.check, color: isDark ? Colors.white : Colors.black)
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}
