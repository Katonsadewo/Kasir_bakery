import 'package:material_ui/material_ui.dart';

/// Meminta satu teks pendek. Null bila dibatalkan.
Future<String?> askText(
  BuildContext context, {
  required String title,
  required String initial,
  required int maxLength,
  String? hint,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _TextDialog(
          title: title, initial: initial, maxLength: maxLength, hint: hint),
    );

class _TextDialog extends StatefulWidget {
  const _TextDialog({
    required this.title,
    required this.initial,
    required this.maxLength,
    this.hint,
  });

  final String title;
  final String initial;
  final int maxLength;
  final String? hint;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: widget.maxLength,
        decoration: InputDecoration(hintText: widget.hint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_controller.text),
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
