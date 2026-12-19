import 'package:material_ui/material_ui.dart';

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
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.outlined(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          tooltip: 'Kurangi $name',
          onPressed: onRemove,
          icon: const Icon(Icons.remove),
        ),
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 36),
          child: Text('$qty',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium),
        ),
        IconButton.filledTonal(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          tooltip: 'Tambah $name',
          onPressed: onAdd,
          icon: const Icon(Icons.add),
        ),
      ],
    );
  }
}
