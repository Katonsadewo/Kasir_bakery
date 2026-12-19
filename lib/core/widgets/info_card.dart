import 'package:material_ui/material_ui.dart';

/// Keterangan penting yang selalu terlihat selama layarnya terbuka.
class InfoCard extends StatelessWidget {
  const InfoCard(this.message, {super.key, this.title});

  final String? title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onTertiaryContainer;
    final title = this.title;
    return Card(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (title != null) ...[
              Text(title,
                  style: theme.textTheme.titleMedium?.copyWith(color: color)),
              const SizedBox(height: 4),
            ],
            Text(message, style: TextStyle(color: color)),
          ],
        ),
      ),
    );
  }
}
