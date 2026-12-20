import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Mengukur tulisan sebelum digambar, supaya kotaknya cukup besar dan tidak ada
/// yang terpotong di ukuran huruf apa pun.
class TextFit {
  TextFit.of(BuildContext context)
      : _scaler = MediaQuery.textScalerOf(context),
        _bold = MediaQuery.boldTextOf(context);

  final TextScaler _scaler;
  final bool _bold;

  Size _size(String text, TextStyle style, [double maxWidth = double.infinity]) {
    final painter = TextPainter(
      text: TextSpan(
          text: text,
          style: _bold ? style.copyWith(fontWeight: FontWeight.bold) : style),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
      textScaler: _scaler,
    )..layout(maxWidth: maxWidth);
    final size = Size(painter.width.ceilToDouble(), painter.height);
    painter.dispose();
    return size;
  }

  double width(String text, TextStyle style) => _size(text, style).width;

  /// Kata terpanjang di [texts]. Kolom yang lebih sempit dari ini memenggal
  /// kata di tengah.
  double widestWord(Iterable<String> texts, TextStyle style) => texts
      .expand((t) => t.split(' '))
      .fold(0.0, (widest, word) => math.max(widest, width(word, style)));

  /// Tinggi yang cukup untuk semua [texts] di lebar [maxWidth].
  double height(Iterable<String> texts, TextStyle style, double maxWidth) =>
      texts.fold(0.0,
          (tallest, t) => math.max(tallest, _size(t, style, maxWidth).height));
}
