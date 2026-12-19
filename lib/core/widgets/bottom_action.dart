import 'package:material_ui/material_ui.dart';

/// Tombol utama di bawah layar, tetap terlihat di atas keyboard. Untuk
/// Scaffold.bottomNavigationBar.
class BottomAction extends StatelessWidget {
  const BottomAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.note,
  });

  final String label;
  final VoidCallback? onPressed;

  /// Keterangan di atas tombol, misal alasan tombolnya mati.
  final String? note;

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        minimum: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (note != null) ...[
              Text(note, textAlign: TextAlign.center),
              const SizedBox(height: 8),
            ],
            FilledButton(
              onPressed: onPressed,
              style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(56)),
              child: Text(label),
            ),
          ],
        ),
      ),
    );
  }
}
