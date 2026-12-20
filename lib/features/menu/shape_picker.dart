import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/widgets/flavor_image.dart';
import '../../domain/flavor_shape.dart';
import '../../domain/menu.dart';

/// Pilihan bentuk gambar untuk semua rasa di satu kategori.
class ShapePicker extends StatelessWidget {
  const ShapePicker({super.key, required this.value, required this.onChanged});

  final FlavorShape value;
  final ValueChanged<FlavorShape> onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 8,
      children: [
        Text('Bentuk gambar', style: Theme.of(context).textTheme.labelLarge),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final shape in FlavorShape.values)
              _ShapeOption(
                shape: shape,
                selected: shape == value,
                onTap: () => onChanged(shape),
              ),
          ],
        ),
      ],
    );
  }
}

/// Satu bentuk; yang terpilih bercentang.
class _ShapeOption extends StatelessWidget {
  const _ShapeOption(
      {required this.shape, required this.selected, required this.onTap});

  final FlavorShape shape;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        inMutuallyExclusiveGroup: true,
        child: Material(
          color: selected ? AppColors.pinkSoft : AppColors.surface,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
                color: selected ? AppColors.ring : AppColors.line, width: 2),
          ),
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 14, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 8,
                children: [
                  FlavorImage(shape: shape, color: defaultFlavorColor),
                  Flexible(
                    child: Text(shape.label,
                        style: Theme.of(context).textTheme.labelLarge),
                  ),
                  if (selected) const Icon(Icons.check, size: 20),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
