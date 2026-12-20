import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Tombol utama di bawah layar, tetap terlihat di atas keyboard. Untuk
/// Scaffold.bottomNavigationBar.
class BottomAction extends StatelessWidget {
  const BottomAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.note,
    this.noteIsError = false,
  });

  final String label;
  final VoidCallback? onPressed;

  /// Keterangan di atas tombol, misal alasan tombolnya mati.
  final String? note;

  /// [note] adalah galat: berwarna dan langsung dibacakan pembaca layar.
  final bool noteIsError;

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.line, width: 1.5)),
      ),
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (note != null) ...[
              Semantics(
                liveRegion: noteIsError,
                child: Text(
                  note,
                  textAlign: TextAlign.center,
                  style: noteIsError
                      ? TextStyle(color: Theme.of(context).colorScheme.error)
                      : null,
                ),
              ),
              const SizedBox(height: 8),
            ],
            FilledButton(
              onPressed: onPressed,
              style: AppButtons.main,
              child: Text(label, textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}
