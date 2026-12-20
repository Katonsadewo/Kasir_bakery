import 'package:material_ui/material_ui.dart';

import '../../domain/flavor_shape.dart';
import '../theme.dart';

/// Gambar kecil satu rasa: bentuk dari kategorinya, warna ([color], ARGB) dari
/// rasanya. Hanya hiasan, jadi nama rasanya harus selalu tertulis di dekatnya.
class FlavorImage extends StatelessWidget {
  const FlavorImage(
      {super.key, required this.shape, required this.color, this.size = 40});

  final FlavorShape shape;
  final int color;
  final double size;

  @override
  Widget build(BuildContext context) => CustomPaint(
      size: Size.square(size), painter: _FlavorPainter(shape, Color(color)));
}

/// Koordinatnya sama dengan gambar di docs/desain/html: kotak 48 x 48.
class _FlavorPainter extends CustomPainter {
  const _FlavorPainter(this.shape, this.glaze);

  final FlavorShape shape;
  final Color glaze;

  static const _center = Offset(24, 24);

  static Paint _fill(Color color) => Paint()..color = color;

  static Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final _edge = _stroke(AppColors.doughLine, 1.2);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48, size.height / 48);
    switch (shape) {
      case FlavorShape.donut:
        canvas
          ..drawCircle(_center, 15, _stroke(AppColors.dough, 14))
          ..drawCircle(_center, 15, _stroke(glaze, 10))
          ..drawCircle(_center, 22, _edge)
          ..drawCircle(_center, 8, _edge);
      case FlavorShape.filled:
        canvas
          ..drawCircle(_center, 21, _fill(AppColors.dough))
          ..drawCircle(_center, 16, _fill(AppColors.bun))
          ..drawCircle(_center, 9, _fill(glaze))
          ..drawCircle(_center, 21, _edge)
          ..drawCircle(_center, 9, _edge);
      case FlavorShape.bread:
        _paintBread(canvas);
      case FlavorShape.cake:
        _paintCake(canvas);
      case FlavorShape.other:
        RRect box(double inset, double radius) => RRect.fromRectAndRadius(
            Rect.fromLTRB(inset, inset, 48 - inset, 48 - inset),
            Radius.circular(radius));
        canvas
          ..drawRRect(box(5, 11), _fill(AppColors.dough))
          ..drawRRect(box(10, 7), _fill(glaze))
          ..drawRRect(box(5, 11), _edge);
    }
  }

  void _paintBread(Canvas canvas) {
    final loaf = Path()
      ..moveTo(4, 30)
      ..cubicTo(4, 18, 13, 11, 24, 11)
      ..relativeCubicTo(11, 0, 20, 7, 20, 19)
      ..relativeCubicTo(0, 5, -5, 7, -20, 7)
      ..cubicTo(9, 37, 4, 35, 4, 30)
      ..close();
    final folds = Path()
      ..moveTo(15, 13.5)
      ..relativeCubicTo(-3, 6, -3, 16, -1, 22.5)
      ..moveTo(24, 11)
      ..lineTo(24, 37)
      ..moveTo(33, 13.5)
      ..relativeCubicTo(3, 6, 3, 16, 1, 22.5);
    final filling =
        Rect.fromCenter(center: const Offset(24, 32), width: 28, height: 7.2);
    canvas
      ..drawPath(loaf, _fill(AppColors.bread))
      ..drawPath(folds, _stroke(AppColors.crust, 2.4))
      ..drawOval(filling, _fill(glaze))
      ..drawOval(filling, _edge)
      ..drawPath(loaf, _edge);
    // Butiran garam.
    for (final (x, y) in const [
      (19.0, 18.0),
      (28.5, 16.5),
      (28.0, 23.0),
      (19.5, 25.0),
      (10.0, 23.0),
      (38.5, 23.0),
    ]) {
      canvas.drawCircle(Offset(x, y), 1.5, _fill(AppColors.surface));
    }
  }

  void _paintCake(Canvas canvas) {
    final body = Path()
      ..moveTo(4, 22)
      ..lineTo(42, 19)
      ..lineTo(42, 38)
      ..lineTo(4, 38)
      ..close();
    final crust = Path()
      ..moveTo(4, 34)
      ..lineTo(42, 33)
      ..lineTo(42, 39)
      ..lineTo(4, 39)
      ..close();
    final top = Path()
      ..moveTo(4, 22)
      ..lineTo(30, 9)
      ..relativeCubicTo(6, 1, 11, 5, 12, 10)
      ..close();
    canvas
      ..drawPath(body, _fill(AppColors.cream))
      ..drawPath(crust, _fill(AppColors.crust))
      ..drawPath(top, _fill(glaze))
      ..drawPath(body, _edge)
      ..drawPath(top, _edge);
  }

  @override
  bool shouldRepaint(_FlavorPainter old) =>
      old.shape != shape || old.glaze != glaze;
}
