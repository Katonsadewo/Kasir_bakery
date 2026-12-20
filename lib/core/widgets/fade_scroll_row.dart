import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Satu baris yang bisa digeser bila tidak muat di [width]; ujungnya memudar
/// dengan tanda panah selama masih ada lagi. Bila muat, semua sama lebar.
class FadeScrollRow extends StatefulWidget {
  const FadeScrollRow(
      {super.key, required this.width, required this.gap, required this.children});

  final double width;
  final double gap;
  final List<Widget> children;

  @override
  State<FadeScrollRow> createState() => _FadeScrollRowState();
}

class _FadeScrollRowState extends State<FadeScrollRow> {
  bool _moreLeft = false;
  bool _moreRight = false;

  bool _update(ScrollMetrics metrics) {
    final left = metrics.extentBefore > 1;
    final right = metrics.extentAfter > 1;
    if (left != _moreLeft || right != _moreRight) {
      setState(() {
        _moreLeft = left;
        _moreRight = right;
      });
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.width,
      child: Stack(
        children: [
          NotificationListener<ScrollMetricsNotification>(
            onNotification: (n) => _update(n.metrics),
            child: NotificationListener<ScrollUpdateNotification>(
              onNotification: (n) => _update(n.metrics),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ConstrainedBox(
                  constraints: BoxConstraints(minWidth: widget.width),
                  child: IntrinsicWidth(
                    child: Row(
                      spacing: widget.gap,
                      children: [
                        for (final child in widget.children)
                          Expanded(child: child),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (_moreLeft) const _Edge(isLeft: true),
          if (_moreRight) const _Edge(isLeft: false),
        ],
      ),
    );
  }
}

class _Edge extends StatelessWidget {
  const _Edge({required this.isLeft});

  final bool isLeft;

  @override
  Widget build(BuildContext context) {
    final outer = isLeft ? Alignment.centerLeft : Alignment.centerRight;
    return Positioned(
      left: isLeft ? 0 : null,
      right: isLeft ? null : 0,
      top: 0,
      bottom: 0,
      width: 36,
      child: IgnorePointer(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: outer,
              end: -outer,
              stops: const [0.6, 1],
              colors: [
                AppColors.background,
                AppColors.background.withValues(alpha: 0),
              ],
            ),
          ),
          child: Align(
            alignment: outer,
            child: Icon(isLeft ? Icons.chevron_left : Icons.chevron_right,
                size: 20),
          ),
        ),
      ),
    );
  }
}
