import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/text_fit.dart';
import '../../core/theme.dart';
import '../../core/widgets/fade_scroll_row.dart';

/// Tab berbentuk pil. Satu baris bila muat, dua baris sampai enam tab, selain
/// itu satu baris yang bisa digeser dan tab aktifnya selalu digeser ke tengah.
class CashierTabs extends StatefulWidget {
  const CashierTabs({
    super.key,
    required this.labels,
    required this.controller,
    required this.width,
    required this.compact,
  });

  final List<String> labels;
  final TabController controller;
  final double width;

  /// Layar pendek: selalu satu baris.
  final bool compact;

  @override
  State<CashierTabs> createState() => _CashierTabsState();
}

class _CashierTabsState extends State<CashierTabs> {
  static const _gap = 4.0;
  static const _columns = 3;

  final _activeKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onChange);
    _showActive();
  }

  @override
  void didUpdateWidget(CashierTabs old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onChange);
      widget.controller.addListener(_onChange);
    }
    _showActive();
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    setState(() {});
    _showActive();
  }

  void _showActive() => WidgetsBinding.instance.addPostFrameCallback((_) {
        final active = _activeKey.currentContext;
        if (active == null || !active.mounted) return;
        // Hanya ada bila sedang dalam baris yang bisa digeser.
        if (Scrollable.maybeOf(active, axis: Axis.horizontal) == null) return;
        Scrollable.ensureVisible(active,
            alignment: 0.5, duration: const Duration(milliseconds: 200));
      });

  @override
  Widget build(BuildContext context) {
    final CashierTabs(:labels, :width) = widget;
    final style = Theme.of(context).textTheme.labelMedium!;
    final fit = TextFit.of(context);
    final widths = [for (final l in labels) fit.width(l, style)];
    final index = widget.controller.index;

    Widget pill(int i, double padding) => _Pill(
          key: i == index ? _activeKey : null,
          label: labels[i],
          style: style,
          padding: padding,
          selected: i == index,
          onTap: () => widget.controller.animateTo(i),
        );

    final total = widths.fold(0.0, (sum, w) => sum + w + 24 + _gap) - _gap;
    if (total <= width) {
      return Row(
        spacing: _gap,
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(flex: (widths[i] + 24).ceil(), child: pill(i, 4)),
        ],
      );
    }

    final cell = (width - _gap * (_columns - 1)) / _columns;
    if (!widget.compact &&
        labels.length <= _columns * 2 &&
        widths.reduce(math.max) + 8 <= cell) {
      return Column(
        spacing: _gap,
        children: [
          for (var row = 0; row < labels.length; row += _columns)
            Row(
              spacing: _gap,
              children: [
                for (var i = row; i < row + _columns; i++)
                  Expanded(
                      child: i < labels.length
                          ? pill(i, 4)
                          : const SizedBox.shrink()),
              ],
            ),
        ],
      );
    }

    return FadeScrollRow(
      width: width,
      gap: _gap,
      children: [for (var i = 0; i < labels.length; i++) pill(i, 14)],
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({
    super.key,
    required this.label,
    required this.style,
    required this.padding,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final TextStyle style;
  final double padding;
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
          color: selected ? AppColors.pink : Colors.transparent,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              alignment: Alignment.center,
              padding: EdgeInsets.symmetric(horizontal: padding),
              child: Text(label, style: style, softWrap: false),
            ),
          ),
        ),
      ),
    );
  }
}
