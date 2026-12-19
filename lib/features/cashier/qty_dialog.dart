import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Meminta jumlah pcs, paling banyak [max]. Null bila dibatalkan.
Future<int?> askQty(
  BuildContext context, {
  required String title,
  required int initial,
  required int max,
}) =>
    showDialog<int>(
      context: context,
      builder: (_) => _QtyDialog(title: title, initial: initial, max: max),
    );

class _QtyDialog extends StatefulWidget {
  const _QtyDialog(
      {required this.title, required this.initial, required this.max});

  final String title;
  final int initial;
  final int max;

  @override
  State<_QtyDialog> createState() => _QtyDialogState();
}

class _QtyDialogState extends State<_QtyDialog> {
  late final _controller = TextEditingController(text: '${widget.initial}');

  @override
  void initState() {
    super.initState();
    // Terpilih semua supaya angka baru langsung menggantikan yang lama.
    _controller.selection =
        TextSelection(baseOffset: 0, extentOffset: _controller.text.length);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int? get _qty => int.tryParse(_controller.text);
  bool get _tooMany => (_qty ?? 0) > widget.max;

  void _save() {
    if (_qty != null && !_tooMany) Navigator.of(context).pop(_qty);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(4),
        ],
        style: const TextStyle(fontSize: 24),
        decoration: InputDecoration(
          labelText: 'Jumlah (pcs)',
          helperText: 'Paling banyak ${widget.max}. Isi 0 untuk menghapus.',
          helperMaxLines: 3,
          errorText: _tooMany ? 'Stok hanya cukup untuk ${widget.max}.' : null,
          errorMaxLines: 3,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _qty == null || _tooMany ? null : _save,
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}
