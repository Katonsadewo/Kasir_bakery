import 'package:material_ui/material_ui.dart';

import '../../data/providers.dart';

/// Memilih sub kategori tujuan, dikelompokkan per kategori. Null bila batal.
Future<String?> askSubcategory(
  BuildContext context, {
  required FullMenu menu,
  required String selectedId,
}) =>
    showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Pilih sub kategori'),
        contentPadding: const EdgeInsets.symmetric(vertical: 16),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final category in menu.categories) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
                child: Semantics(
                  header: true,
                  child: Text('Kategori ${category.category.name}',
                      style: Theme.of(context).textTheme.titleSmall),
                ),
              ),
              for (final single in category.singles)
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  minTileHeight: 48,
                  selected: single.product.id == selectedId,
                  leading: Icon(single.product.id == selectedId
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked),
                  title: Text(single.name),
                  subtitle: isStopped(single)
                      ? const Text('Berhenti dijual')
                      : null,
                  onTap: () => Navigator.of(context).pop(single.product.id),
                ),
            ],
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Batal'),
          ),
        ],
      ),
    );

/// Sub kategori atau kategorinya berhenti dijual, jadi rasanya ikut.
bool isStopped(SingleWithFlavors single) =>
    !single.product.isActive || !single.category.isActive;
