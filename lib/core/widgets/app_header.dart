import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// AppBar dengan keterangan kecil di bawah judul.
class AppHeader extends StatelessWidget implements PreferredSizeWidget {
  const AppHeader(
      {super.key, required this.title, this.subtitle, this.actions});

  final String title;

  /// Null bila tidak ada, atau bila layarnya terlalu pendek.
  final String? subtitle;
  final List<Widget>? actions;

  /// Cukup untuk judul dan keterangan saat huruf diperbesar; AppBar sendiri
  /// membatasi pembesaran judulnya.
  @override
  Size get preferredSize => Size.fromHeight(subtitle == null ? 56 : 68);

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return AppBar(
      toolbarHeight: preferredSize.height,
      actions: actions,
      // Diperkecil bila tidak muat, supaya tidak terpotong.
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FittedBox(fit: BoxFit.scaleDown, child: Text(title)),
          if (subtitle != null)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(subtitle,
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: AppColors.muted)),
            ),
        ],
      ),
    );
  }
}
