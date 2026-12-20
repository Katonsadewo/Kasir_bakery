import 'package:material_ui/material_ui.dart';

import '../../core/theme.dart';

/// Uang diterima paling banyak, untuk menahan salah tekan.
const maxCash = 99999999;

/// Uang setelah tombol [key] ('0' sampai '9', atau '000') ditekan. Tidak
/// berubah bila hasilnya melebihi [maxCash].
int typeCash(int amount, String key) {
  final typed = int.parse('$amount$key');
  return typed > maxCash ? amount : typed;
}

/// Uang setelah satu angka terakhir dihapus.
int eraseCash(int amount) => amount ~/ 10;

/// Tombol angka untuk uang. Tingginya mengikuti ruang yang ada, 48 sampai 72.
class CashKeypad extends StatelessWidget {
  const CashKeypad({super.key, required this.onKey, required this.onErase});

  /// Null mematikan semua tombol.
  final ValueChanged<String>? onKey;
  final VoidCallback? onErase;

  static const _gap = 6.0;
  static const _rows = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    ['000', '0', _erase],
  ];
  static const _erase = 'hapus';

  @override
  Widget build(BuildContext context) {
    final onKey = this.onKey;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 72 * 4 + _gap * 3),
      child: Column(
        spacing: _gap,
        children: [
          for (final row in _rows)
            Expanded(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: _gap,
                  children: [
                    for (final key in row)
                      Expanded(
                        child: key == _erase
                            ? _Key(
                                onPressed: onErase,
                                child: const Icon(Icons.backspace_outlined,
                                    semanticLabel: 'Hapus satu angka'),
                              )
                            : _Key(
                                onPressed:
                                    onKey == null ? null : () => onKey(key),
                                child: Text(key),
                              ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.onPressed, required this.child});

  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => OutlinedButton(
        onPressed: onPressed,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: EdgeInsets.zero,
          side: const BorderSide(color: AppColors.line, width: 1.5),
          textStyle: Theme.of(context)
              .textTheme
              .headlineSmall
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
        child: FittedBox(fit: BoxFit.scaleDown, child: child),
      );
}
