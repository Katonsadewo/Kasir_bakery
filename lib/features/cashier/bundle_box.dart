import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';
import '../../core/widgets/flavor_image.dart';
import '../../domain/flavor_shape.dart';

/// Satu tempat di kotak paket. [name] null = masih kosong.
typedef BundleSlot = ({
  String kind,
  String? name,
  FlavorShape shape,
  int color,
  VoidCallback? onRemove,
});

/// Gambar kotak paket: isi yang sudah dipilih dan tempat yang masih kosong.
/// Ketuk isinya untuk mengeluarkan.
class BundleBox extends StatelessWidget {
  const BundleBox({super.key, required this.slots});

  final List<BundleSlot> slots;

  static const _gap = 8.0;
  static const _slotHeight = 76.0;

  static int _columnsOf(int count) => switch (count) {
        <= 3 => count,
        4 => 2,
        <= 9 => 3,
        _ => 4,
      };

  /// Perkiraan tinggi, untuk memutuskan apakah kotaknya bisa menetap di atas.
  static double heightOf(int count, TextScaler scaler) =>
      (count / _columnsOf(count)).ceil() * (_slotHeight + _gap) +
      24 +
      scaler.scale(13) * 1.35 * 2;

  @override
  Widget build(BuildContext context) {
    if (slots.isEmpty) return const SizedBox.shrink();
    final columns = _columnsOf(slots.length);
    return Semantics(
      container: true,
      label: 'Isi kotak',
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: AppColors.pinkStrong,
            borderRadius: BorderRadius.circular(20)),
        child: Column(
          spacing: _gap,
          children: [
            for (var row = 0; row < slots.length; row += columns)
              Row(
                spacing: _gap,
                children: [
                  for (var i = row; i < row + columns; i++)
                    Expanded(
                      child: i < slots.length
                          ? _Slot(slots[i])
                          : const SizedBox.shrink(),
                    ),
                ],
              ),
            Text(
              'Ketuk isi kotak untuk mengeluarkannya',
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: AppColors.onPinkMuted),
            ),
          ],
        ),
      ),
    );
  }
}

class _Slot extends StatelessWidget {
  const _Slot(this.slot);

  final BundleSlot slot;

  static final _radius = BorderRadius.circular(14);

  @override
  Widget build(BuildContext context) {
    final BundleSlot(:kind, :name, :shape, :color, :onRemove) = slot;
    if (name == null) {
      return Semantics(
        label: 'Kosong, $kind',
        excludeSemantics: true,
        child: CustomPaint(
          foregroundPainter: const _DashedBorder(),
          child: SizedBox(
            height: BundleBox._slotHeight,
            child: Padding(
              padding: const EdgeInsets.all(6),
              // Nama jenis diperkecil bila tidak muat.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(kind,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                        color: AppColors.onPinkMuted)),
              ),
            ),
          ),
        ),
      );
    }
    return Tooltip(
      message: 'Keluarkan $name',
      child: Semantics(
        button: true,
        child: Material(
          color: AppColors.slot,
          borderRadius: _radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onRemove,
            child: SizedBox(
              height: BundleBox._slotHeight,
              child: Center(
                  child: FlavorImage(shape: shape, color: color, size: 62)),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedBorder extends CustomPainter {
  const _DashedBorder();

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppColors.lineDashed
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    final outline = Path()
      ..addRRect(_Slot._radius.toRRect(Offset.zero & size).deflate(1));
    for (final metric in outline.computeMetrics()) {
      for (var at = 0.0; at < metric.length; at += 10) {
        canvas.drawPath(metric.extractPath(at, at + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorder old) => false;
}
