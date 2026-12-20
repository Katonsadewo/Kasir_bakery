import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/text_fit.dart';
import '../../core/theme.dart';
import '../../domain/availability.dart';

/// Ukuran kotak rasa di satu grid, dihitung dari nama rasa dan besar huruf:
/// kata tidak dipenggal, nama panjang turun baris, dan tinggi semua kotak sama
/// walau stok atau tandanya berubah.
class FlavorTileLayout {
  const FlavorTileLayout._({
    required this.columns,
    required this.gap,
    required this.height,
    required this.image,
    required this.imageArea,
    required this.space,
    required this.name,
    required this.small,
  });

  /// [target] = lebar kotak yang diinginkan. [lines] = jumlah baris kecil di
  /// bawah nama, misal harga dan sisa.
  factory FlavorTileLayout.of(
    BuildContext context, {
    required double width,
    required double target,
    required double gap,
    required double image,
    required double space,
    required double minHeight,
    required TextStyle name,
    required TextStyle small,
    required Iterable<String> names,
    required int lines,
  }) {
    final fit = TextFit.of(context);
    // Huruf boleh mengecil sampai 13 supaya kolomnya tidak berkurang.
    final smaller = name.copyWith(fontSize: math.min(13, name.fontSize!));
    // Satu kata yang sangat panjang tidak boleh menghabiskan satu baris penuh.
    final word = math.min(
        fit.widestWord(names, smaller), (width - gap) / 2 - _padding);
    final columns = math.max(
        1, (width + gap) ~/ (math.max(target, word + _padding) + gap));
    final inner = (width - gap * (columns - 1)) / columns - _padding;
    final nameStyle = fit.widestWord(names, name) <= inner ? name : smaller;

    // Tanda habis menutupi gambar dan boleh dua atau tiga baris.
    final imageArea = math.max(
        image,
        fit.height(BlockLabel.values, small.merge(BlockLabel.style),
                inner - BlockLabel.padding * 2) +
            4);
    final height = imageArea +
        fit.height(names, nameStyle, inner) +
        lines * fit.height(const ['0'], small, inner) +
        space * math.max(2, lines + 1) +
        // Jarak dalam baris sisa, dan ruang atas bawah.
        (lines > 1 ? 2 : 0) +
        16;
    return FlavorTileLayout._(
      columns: columns,
      gap: gap,
      height: math.max(minHeight, height.ceilToDouble()),
      image: image,
      imageArea: imageArea,
      space: space,
      name: nameStyle,
      small: small,
    );
  }

  /// Garis tepi dan jarak kiri kanan di dalam kotak.
  static const _padding = 10.0;

  final int columns;
  final double gap;
  final double height;
  final double image;
  final double imageArea;
  final double space;
  final TextStyle name;
  final TextStyle small;

  SliverGridDelegate get grid => SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: columns,
        mainAxisExtent: height,
        mainAxisSpacing: gap,
        crossAxisSpacing: gap,
      );
}

/// Alasan singkat di atas gambar rasa yang tidak bisa dipilih.
class BlockLabel extends StatelessWidget {
  const BlockLabel(this.text, {super.key, this.semanticsLabel});

  static const soldOut = 'Habis hari ini';
  static const outOfStock = 'Stok habis';
  static const allTaken = 'Semua sudah di pesanan';
  static const values = [soldOut, outOfStock, allTaken];

  static const padding = 4.0;
  static const style =
      TextStyle(color: AppColors.surface, fontWeight: FontWeight.w700);

  /// Null bila rasa ini masih bisa ditambah; [left] = sisa setelah semua yang
  /// sudah dipilih.
  static String? reasonOf(Availability stock, String flavorId,
      {required int left}) {
    if (stock.isSoldOut(flavorId)) return soldOut;
    if (left > 0) return null;
    return (stock.levelOf(flavorId)?.available ?? 0) <= 0
        ? outOfStock
        : allTaken;
  }

  final String text;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: padding, vertical: 2),
        decoration: BoxDecoration(
            color: AppColors.ink, borderRadius: BorderRadius.circular(10)),
        child: Text(text,
            semanticsLabel: semanticsLabel, textAlign: TextAlign.center),
      );
}

/// Kotak satu rasa: gambar, nama, dan baris kecil [below]; dipakai di tab
/// satuan dan pilih rasa paket.
class FlavorTileBox extends StatelessWidget {
  const FlavorTileBox({
    super.key,
    required this.layout,
    required this.image,
    required this.name,
    required this.qty,
    required this.enabled,
    required this.onTap,
    this.onLongPress,
    this.block,
    this.below = const [],
  });

  final FlavorTileLayout layout;
  final Widget image;
  final String name;

  /// Jumlah yang sudah dipilih; 0 = tanpa lencana.
  final int qty;

  /// Salah membuat kotaknya redup.
  final bool enabled;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Widget? block;
  final List<Widget> below;

  @override
  Widget build(BuildContext context) {
    final selected = qty > 0;
    final muted = selected ? AppColors.onPinkMuted : AppColors.muted;
    return Material(
      color: selected
          ? AppColors.pinkSoft
          : enabled
              ? AppColors.surface
              : AppColors.tileOff,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
            color: selected ? AppColors.ring : AppColors.line, width: 2),
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: layout.space,
                children: [
                  SizedBox(
                    height: layout.imageArea,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Opacity(opacity: enabled ? 1 : 0.35, child: image),
                        if (block case final block?)
                          DefaultTextStyle.merge(
                              style: layout.small.merge(BlockLabel.style),
                              child: block),
                      ],
                    ),
                  ),
                  Text(name,
                      textAlign: TextAlign.center,
                      style: layout.name
                          .copyWith(color: enabled ? AppColors.ink : muted)),
                  DefaultTextStyle.merge(
                    style: layout.small.copyWith(color: muted),
                    textAlign: TextAlign.center,
                    child: Column(
                        spacing: layout.space,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // Selalu satu baris; diperkecil bila tidak muat.
                          for (final line in below)
                            FittedBox(fit: BoxFit.scaleDown, child: line),
                        ]),
                  ),
                ],
              ),
            ),
            if (selected)
              Positioned(top: 4, right: 4, child: _QtyBadge(qty)),
          ],
        ),
      ),
    );
  }
}

class _QtyBadge extends StatelessWidget {
  const _QtyBadge(this.qty);

  final int qty;

  @override
  Widget build(BuildContext context) => Container(
        constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: const ShapeDecoration(
            color: AppColors.berry, shape: StadiumBorder()),
        child: Text(
          '$qty',
          semanticsLabel: '$qty dipilih',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: AppColors.surface, fontWeight: FontWeight.w800),
        ),
      );
}

/// "14 sisa", untuk rasa yang punya stok sendiri.
class LeftPill extends StatelessWidget {
  const LeftPill(this.left, {super.key, required this.selected});

  final int left;
  final bool selected;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 1),
        decoration: BoxDecoration(
            color: selected ? AppColors.surface : AppColors.pinkSoft,
            borderRadius: BorderRadius.circular(10)),
        child:
            Text('$left sisa', style: const TextStyle(color: AppColors.ink)),
      );
}
