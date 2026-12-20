import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/format.dart';
import '../../core/navigation.dart';
import '../../core/theme.dart';
import '../../core/widgets/app_header.dart';
import '../../core/widgets/bottom_action.dart';
import '../../core/widgets/error_card.dart';
import '../../core/widgets/fade_scroll_row.dart';
import '../../core/widgets/money_field.dart' show formatThousands;
import '../../data/providers.dart';
import '../../domain/cart.dart';
import 'cash_keypad.dart';
import 'receipt_screen.dart';

/// Tunai atau QRIS fisik. [total] dan [pieces] dibekukan karena keranjang
/// langsung dikosongkan begitu transaksi tersimpan.
class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({super.key, required this.total, required this.pieces});

  final int total;
  final int pieces;

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  final _reference = TextEditingController();
  final _scroll = ScrollController();
  bool _isCash = true;
  int _received = 0;
  bool _busy = false;

  /// Alasan transaksi ditolak; tetap tampil sampai dicoba lagi.
  String? _error;

  @override
  void dispose() {
    _reference.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _type(String key) =>
      setState(() => _received = typeCash(_received, key));

  void _erase() => setState(() => _received = eraseCash(_received));

  /// Angka dan Backspace dari keyboard fisik, bila ada.
  KeyEventResult _onHardwareKey(FocusNode node, KeyEvent event) {
    if (!_isCash || _busy || event is KeyUpEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.backspace) {
      _erase();
      return KeyEventResult.handled;
    }
    final character = event.character;
    if (character == null || !RegExp(r'^[0-9]$').hasMatch(character)) {
      return KeyEventResult.ignored;
    }
    _type(character);
    return KeyEventResult.handled;
  }

  Future<void> _pay(PaymentInput payment) async {
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saleId = await ref.read(cartProvider.notifier).checkout(payment);
      // Bila terkunci selagi menyimpan, transaksinya ada di riwayat.
      if (mounted) replaceIfCurrent(context, ReceiptScreen(saleId: saleId));
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = messageOf(e);
      });
      // Pesannya ada di paling atas.
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cashier = ref.watch(sessionProvider)?.name;
    final canPay = !_busy && (!_isCash || _received >= widget.total);
    return PopScope(
      canPop: !_busy,
      child: Focus(
        autofocus: true,
        onKeyEvent: _onHardwareKey,
        child: Scaffold(
          appBar: AppHeader(
            title: 'Pembayaran',
            subtitle: '${widget.pieces} pcs'
                '${cashier == null ? '' : ', kasir $cashier'}',
          ),
          body: SafeArea(
            bottom: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: LayoutBuilder(
                    builder: (context, box) => _body(box.biggest)),
              ),
            ),
          ),
          bottomNavigationBar: BottomAction(
            label: _isCash ? 'Selesai' : 'Sudah dibayar',
            onPressed: canPay
                ? () => _pay(_isCash
                    ? PaymentInput.cash(_received)
                    : PaymentInput.qris(reference: _reference.text))
                : null,
          ),
        ),
      ),
    );
  }

  Widget _body(Size size) {
    final text = Theme.of(context).textTheme;
    final error = _error;
    final width = size.width - 32;
    // HP pendek: totalnya sebaris supaya tombol angka tetap terlihat semua.
    final compact = size.height < 560;
    final total = Text(formatRupiah(widget.total),
        style: compact ? text.headlineLarge : text.displayLarge);
    final totalLabel = Text('Total',
        style: text.bodyMedium?.copyWith(color: AppColors.muted));

    return CustomScrollView(
      controller: _scroll,
      slivers: [
        // Jaraknya di dalam, supaya isinya pas setinggi layar.
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null)
                  ErrorCard(
                    error,
                    action: OutlinedButton(
                      onPressed: () => popIfCurrent(context),
                      child: const Text('Kembali ke pesanan'),
                    ),
                  ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: compact
                      ? Row(spacing: 12, children: [totalLabel, total])
                      : Column(children: [totalLabel, total]),
                ),
                SizedBox(height: compact ? 6 : 12),
                _MethodSwitch(
                  isCash: _isCash,
                  onChanged: _busy
                      ? null
                      : (isCash) => setState(() => _isCash = isCash),
                ),
                SizedBox(height: compact ? 8 : 16),
                if (_isCash)
                  ..._cashForm(width, compact: compact)
                else
                  ..._qrisForm(text),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Widget> _cashForm(double width, {required bool compact}) {
    final change = _received - widget.total;
    final isShort = change < 0;
    final gap = SizedBox(height: compact ? 8 : 12);
    return [
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [
            Expanded(
              child: _AmountBox(
                label: 'Uang diterima',
                amount: _received,
                color: AppColors.surface,
                ink: AppColors.ink,
                labelInk: AppColors.muted,
                line: AppColors.lineButton,
              ),
            ),
            Expanded(
              child: _AmountBox(
                label: isShort ? 'Kurang' : 'Kembalian',
                amount: change.abs(),
                color: isShort ? AppColors.warnBg : AppColors.okBg,
                ink: isShort ? AppColors.warnInk : AppColors.okInk,
              ),
            ),
          ],
        ),
      ),
      gap,
      FadeScrollRow(
        width: width,
        gap: 6,
        children: [
          for (final amount in quickCashOptions(widget.total))
            _QuickCash(
              label: amount == widget.total
                  ? 'Uang pas'
                  : formatThousands(amount),
              selected: amount == _received,
              onPressed:
                  _busy ? null : () => setState(() => _received = amount),
            ),
        ],
      ),
      gap,
      Expanded(
        child: Align(
          alignment: Alignment.topCenter,
          child: CashKeypad(
            onKey: _busy ? null : _type,
            onErase: _busy || _received == 0 ? null : _erase,
          ),
        ),
      ),
    ];
  }

  List<Widget> _qrisForm(TextTheme text) {
    final steps = [
      'Minta pembeli memindai QRIS toko dan membayar '
          '${formatRupiah(widget.total)}.',
      'Cek notifikasi uang masuk. Nominalnya harus sama.',
      'Kalau uang sudah masuk, tekan Sudah dibayar.',
    ];
    return [
      for (final (i, step) in steps.indexed)
        Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.line, width: 1.5),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 14,
            children: [
              Text('${i + 1}', style: text.titleLarge),
              Expanded(child: Text(step, style: text.bodyLarge)),
            ],
          ),
        ),
      const SizedBox(height: 8),
      TextField(
        controller: _reference,
        enabled: !_busy,
        maxLength: 40,
        decoration:
            const InputDecoration(labelText: 'Nomor referensi (boleh kosong)'),
      ),
    ];
  }
}

/// Pilihan Tunai atau QRIS.
class _MethodSwitch extends StatelessWidget {
  const _MethodSwitch({required this.isCash, required this.onChanged});

  final bool isCash;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final onChanged = this.onChanged;
    Widget option(String label, bool value) => Expanded(
          child: Semantics(
            selected: value == isCash,
            inMutuallyExclusiveGroup: true,
            child: FilledButton(
              onPressed: onChanged == null ? null : () => onChanged(value),
              style: FilledButton.styleFrom(
                backgroundColor:
                    value == isCash ? AppColors.pink : AppColors.pinkSoft,
                disabledBackgroundColor:
                    value == isCash ? AppColors.pink : AppColors.pinkSoft,
                disabledForegroundColor: AppColors.ink,
                textStyle: Theme.of(context).textTheme.titleMedium,
              ),
              child: Text(label),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
          color: AppColors.pinkSoft, borderRadius: BorderRadius.circular(20)),
      child: Row(
          spacing: 4, children: [option('Tunai', true), option('QRIS', false)]),
    );
  }
}

/// Uang diterima, kembalian, atau kekurangannya.
class _AmountBox extends StatelessWidget {
  const _AmountBox({
    required this.label,
    required this.amount,
    required this.color,
    required this.ink,
    this.labelInk,
    this.line,
  });

  final String label;
  final int amount;
  final Color color;
  final Color ink;
  final Color? labelInk;
  final Color? line;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: line ?? color, width: 1.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: text.bodySmall?.copyWith(color: labelInk ?? ink)),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(formatRupiah(amount),
                  softWrap: false,
                  style: text.headlineSmall?.copyWith(color: ink)),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickCash extends StatelessWidget {
  const _QuickCash(
      {required this.label, required this.selected, required this.onPressed});

  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
        selected: selected,
        child: OutlinedButton(
          onPressed: onPressed,
          style: OutlinedButton.styleFrom(
            backgroundColor: selected ? AppColors.pinkStrong : null,
            padding: const EdgeInsets.symmetric(horizontal: 4),
            textStyle: Theme.of(context).textTheme.labelMedium,
          ),
          child: Text(label, softWrap: false),
        ),
      );
}
