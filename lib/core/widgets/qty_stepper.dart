import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Tombol kurang, jumlah, tombol tambah. Tombol mati bila aksinya null.
class QtyStepper extends StatelessWidget {
  const QtyStepper({
    super.key,
    required this.name,
    required this.qty,
    required this.onRemove,
    required this.onAdd,
  });

  /// Nama barang untuk keterangan tombol.
  final String name;
  final int qty;
  final VoidCallback? onRemove;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    IconButton button(
            IconData icon, Color color, String tooltip, VoidCallback? onTap) =>
        IconButton(
          style: IconButton.styleFrom(
            fixedSize: const Size.square(48),
            backgroundColor: color,
            disabledBackgroundColor: AppColors.disabledBg,
            disabledForegroundColor: AppColors.disabledInk,
          ),
          tooltip: tooltip,
          onPressed: onTap,
          icon: Icon(icon, size: 22),
        );

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(Icons.remove, AppColors.pinkSoft, 'Kurangi $name', onRemove),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 36),
          child: Text('$qty',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium),
        ),
        button(Icons.add, AppColors.pink, 'Tambah $name', onAdd),
      ],
    );
  }
}
