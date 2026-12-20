import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Numpad PIN 4 sampai 6 angka. [onSubmit] dipanggil saat tombol OK ditekan,
/// lalu isian dikosongkan lagi.
class PinPad extends StatefulWidget {
  const PinPad({super.key, required this.onSubmit, this.errorText});

  final Future<void> Function(String pin) onSubmit;
  final String? errorText;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  static const _minLength = 4;
  static const _maxLength = 6;

  String _pin = '';
  bool _busy = false;

  void _add(String digit) {
    if (_pin.length < _maxLength) setState(() => _pin += digit);
  }

  void _backspace() {
    if (_pin.isNotEmpty) {
      setState(() => _pin = _pin.substring(0, _pin.length - 1));
    }
  }

  Future<void> _submit() async {
    // Ketukan kedua sebelum layar digambar ulang diabaikan.
    if (_busy) return;
    final pin = _pin;
    setState(() => _busy = true);
    try {
      await widget.onSubmit(pin);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pin = '';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final canSubmit = !_busy && _pin.length >= _minLength;

    Widget digit(String d) => _PadKey(
          onPressed: _busy ? null : () => _add(d),
          child: Text(d, style: const TextStyle(fontSize: 26)),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: '${_pin.length} angka terisi',
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < _maxLength; i++)
                Container(
                  width: 16,
                  height: 16,
                  margin: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _pin.length ? colors.primary : null,
                    border: Border.all(
                      color: i < _minLength ? colors.primary : colors.outlineVariant,
                      width: 2,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Center(
            child: Text(
              widget.errorText ?? '',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.error),
            ),
          ),
        ),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(children: [for (final d in row) digit(d)]),
        Row(
          children: [
            _PadKey(
              onPressed: _busy || _pin.isEmpty ? null : _backspace,
              child: const Icon(Icons.backspace_outlined, semanticLabel: 'Hapus'),
            ),
            digit('0'),
            _PadKey(
              filled: true,
              onPressed: canSubmit ? _submit : null,
              child: const Text('OK', style: TextStyle(fontSize: 20)),
            ),
          ],
        ),
      ],
    );
  }
}

class _PadKey extends StatelessWidget {
  const _PadKey({required this.onPressed, required this.child, this.filled = false});

  final VoidCallback? onPressed;
  final Widget child;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.fromHeight(64)),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: FilledButton(
          onPressed: onPressed,
          style: filled ? style : style.merge(AppButtons.second),
          child: child,
        ),
      ),
    );
  }
}
