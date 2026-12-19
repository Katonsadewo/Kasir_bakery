import 'package:material_ui/material_ui.dart';

import '../app_exception.dart';

/// Pengganti isi layar saat datanya gagal dimuat.
class LoadError extends StatelessWidget {
  const LoadError({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(messageOf(error), textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: onRetry,
              style: FilledButton.styleFrom(minimumSize: const Size(120, 48)),
              child: const Text('Coba lagi'),
            ),
          ],
        ),
      ),
    );
  }
}
