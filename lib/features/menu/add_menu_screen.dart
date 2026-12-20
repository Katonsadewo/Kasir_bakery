import 'package:material_ui/material_ui.dart';

import '../../core/navigation.dart';
import '../../core/widgets/info_card.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../domain/flavor_shape.dart';
import 'flavor_form_screen.dart';
import 'menu_form.dart';
import 'shape_picker.dart';

/// Menambah sub kategori di [category], atau menu lain bila null. Setelah
/// tersimpan langsung ke form rasa, karena tanpa rasa belum tampil di kasir.
class AddMenuScreen extends StatefulWidget {
  const AddMenuScreen({super.key, this.category});

  final Category? category;

  @override
  State<AddMenuScreen> createState() => _AddMenuScreenState();
}

class _AddMenuScreenState extends State<AddMenuScreen> {
  final _name = TextEditingController();
  FlavorShape _shape = FlavorShape.other;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save(MenuRepository menu, User actor) async {
    final category = widget.category;
    final product = category == null
        ? await menu.addCategory(
            actor: actor, name: _name.text, shape: _shape)
        : await menu.addSubcategory(
            actor: actor, categoryId: category.id, name: _name.text);
    if (mounted) {
      replaceIfCurrent(
          context, FlavorFormScreen(subcategoryId: product.id, isFirst: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final category = widget.category;
    return MenuForm(
      title: category == null ? 'Tambah menu lain' : 'Tambah sub kategori',
      missing: cleanName(_name.text).isEmpty ? 'Isi namanya dulu.' : null,
      onSave: _save,
      children: [
        InfoCard(category?.stockItemId == null
            ? 'Tiap rasa punya stok sendiri, mulai dari 0. Isi produksinya di '
                'Stok hari ini supaya bisa dijual.'
            : 'Memakai stok ${category!.name}: tiap pcs yang terjual '
                'mengurangi stok ${category.name}.',
            title: category == null ? null : 'Di kategori ${category.name}'),
        const SizedBox(height: 24),
        MenuNameField(
          controller: _name,
          label: category == null ? 'Nama menu' : 'Nama sub kategori',
          helperText: 'Setelah ini isi rasa dan harganya.',
          onChanged: () => setState(() {}),
        ),
        // Sub kategori mengikuti bentuk kategorinya.
        if (category == null) ...[
          const SizedBox(height: 16),
          ShapePicker(
            value: _shape,
            onChanged: (shape) => setState(() => _shape = shape),
          ),
        ],
      ],
    );
  }
}
