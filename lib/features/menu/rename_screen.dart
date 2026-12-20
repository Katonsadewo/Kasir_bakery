import 'package:material_ui/material_ui.dart';

import '../../core/widgets/info_card.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import 'menu_form.dart';

/// Mengganti nama [category], atau nama [single] di dalamnya.
class RenameScreen extends StatefulWidget {
  const RenameScreen({super.key, required this.category, this.single});

  final CategoryMenu category;
  final SingleWithFlavors? single;

  @override
  State<RenameScreen> createState() => _RenameScreenState();
}

class _RenameScreenState extends State<RenameScreen> {
  late final String _oldName =
      widget.single?.name ?? widget.category.category.name;
  late final _name = TextEditingController(text: _oldName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save(MenuRepository menu, User actor) async {
    final name = _name.text;
    if (widget.single case final single?) {
      await menu.renameSubcategory(
          actor: actor, subcategoryId: single.product.id, name: name);
    } else {
      await menu.renameCategory(
          actor: actor, categoryId: widget.category.category.id, name: name);
    }
    if (mounted) {
      closeMenuForm(context, '$_oldName sekarang bernama ${cleanName(name)}.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final CategoryMenu(:category, :isPaired) = widget.category;
    final isCategory = widget.single == null;
    return MenuForm(
      title: isCategory ? 'Ubah nama kategori' : 'Ubah nama sub kategori',
      missing: cleanName(_name.text).isEmpty ? 'Isi namanya dulu.' : null,
      onSave: _save,
      children: [
        MenuNameField(
          controller: _name,
          label: isCategory ? 'Nama kategori' : 'Nama sub kategori',
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 16),
        InfoCard([
          if (isPaired)
            'Nama kategori dan sub kategorinya sama, jadi keduanya ikut '
                'berubah.',
          // Stok menu lain bernama sama dengan label rasanya.
          if (isCategory || category.stockItemId == null)
            'Nama stoknya ikut berubah.',
          'Nama paket tidak ikut berubah.',
          'Struk dan laporan lama tetap memakai nama lama.',
        ].join(' ')),
      ],
    );
  }
}
