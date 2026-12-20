import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Kesalahan yang tetap tampil sampai diperbaiki, langsung dibacakan pembaca
/// layar, dengan tombol jalan keluarnya.
class ErrorCard extends StatelessWidget {
  const ErrorCard(this.message, {super.key, this.action});

  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.errorBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.error, width: 1.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(message,
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(color: AppColors.error)),
          ),
          if (action != null) action,
        ],
      ),
    );
  }
}
