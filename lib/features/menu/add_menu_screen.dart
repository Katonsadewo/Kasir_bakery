import 'package:material_ui/material_ui.dart';

import '../../core/navigation.dart';
import '../../core/widgets/info_card.dart';
import '../../core/widgets/money_field.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import 'flavor_form_screen.dart';
import 'menu_form.dart';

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
  int? _price;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save(MenuRepository menu, User actor) async {
    final category = widget.category;
    final product = category == null
        ? await menu.addCategory(
            actor: actor, name: _name.text, price: _price!)
        : await menu.addSubcategory(
            actor: actor,
            categoryId: category.id,
            name: _name.text,
            price: _price!);
    if (mounted) {
      replaceIfCurrent(
          context, FlavorFormScreen(subcategory: product, isFirst: true));
    }
  }

  @override
  Widget build(BuildContext context) {
    final category = widget.category;
    return MenuForm(
      title: category == null ? 'Tambah menu lain' : 'Tambah sub kategori',
      missing: _name.text.trim().isEmpty
          ? 'Isi namanya dulu.'
          : missingPrice(_price),
      onSave: _save,
      children: [
        InfoCard(category?.stockItemId == null
            ? 'Tanpa hitungan stok: selalu bisa dijual, kecuali rasanya '
                'ditandai habis.'
            : 'Memakai stok ${category!.name}: tiap pcs yang terjual '
                'mengurangi stok ${category.name}.',
            title: category == null ? null : 'Di kategori ${category.name}'),
        const SizedBox(height: 24),
        MenuNameField(
          controller: _name,
          label: category == null ? 'Nama menu' : 'Nama sub kategori',
          helperText: 'Periksa ejaannya. Nama ini tidak bisa diubah setelah '
              'disimpan.',
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 16),
        MoneyField(
          label: 'Harga per pcs',
          autofocus: false,
          onChanged: (price) => setState(() => _price = price),
        ),
      ],
    );
  }
}
