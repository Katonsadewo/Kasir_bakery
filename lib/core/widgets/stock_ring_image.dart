import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/flavor_shape.dart';
import '../theme.dart';

/// Cincin sisa stok: [fill] 0 sampai 1. Berlubang untuk donat, tengahnya berisi
/// untuk bentuk lain. Hanya hiasan, jadi angka sisanya harus selalu tertulis di
/// sebelahnya.
class StockRingImage extends StatelessWidget {
  const StockRingImage(
      {super.key, required this.fill, required this.shape, this.size = 40});

  final double fill;
  final FlavorShape shape;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
      size: Size.square(size),
      painter: _RingPainter(fill, filled: shape != FlavorShape.donut));
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.fill, {required this.filled});

  final double fill;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    // Ukuran dari docs/desain/html: kotak 40, jari-jari 14, tebal 9.
    canvas.scale(size.width / 40, size.height / 40);
    const center = Offset(20, 20);
    Paint stroke(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9;

    if (filled) {
      canvas.drawCircle(center, 14, Paint()..color = AppColors.surface);
    }
    canvas
      ..drawCircle(center, 14, stroke(AppColors.surface))
      ..drawArc(Rect.fromCircle(center: center, radius: 14), -math.pi / 2,
          2 * math.pi * fill, false, stroke(AppColors.ring));
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.fill != fill || old.filled != filled;
}
