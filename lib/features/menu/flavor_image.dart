import 'package:material_ui/material_ui.dart';

/// Gambar kecil satu rasa: donat dengan olesan [color] (ARGB). Garis tepinya
/// gelap supaya warna terang pun terlihat di latar terang. Hanya hiasan, jadi
/// nama rasanya harus selalu tertulis di dekatnya.
class FlavorImage extends StatelessWidget {
  const FlavorImage({super.key, required this.color, this.size = 36});

  final int color;
  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: _DonutPainter(Color(color)));
}

class _DonutPainter extends CustomPainter {
  const _DonutPainter(this.glaze);

  static const _dough = Color(0xFFE9BC7C);
  static const _outline = Color(0xFF6B4226);

  final Color glaze;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final line = size.shortestSide / 24;
    final radius = size.shortestSide / 2 - line / 2;

    void ring(double outer, double inner, Color color) {
      final path = Path()
        ..fillType = PathFillType.evenOdd
        ..addOval(Rect.fromCircle(center: center, radius: radius * outer))
        ..addOval(Rect.fromCircle(center: center, radius: radius * inner));
      canvas
        ..drawPath(path, Paint()..color = color)
        ..drawPath(
            path,
            Paint()
              ..color = _outline
              ..style = PaintingStyle.stroke
              ..strokeWidth = line);
    }

    ring(1, 0.3, _dough);
    ring(0.82, 0.3, glaze);
  }

  @override
  bool shouldRepaint(_DonutPainter old) => old.glaze != glaze;
}
