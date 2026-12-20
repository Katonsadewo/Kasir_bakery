import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/format.dart';
import '../../core/navigation.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/money_field.dart';
import '../../data/providers.dart';
import '../../domain/cart.dart';
import 'receipt_screen.dart';

/// Tunai atau QRIS fisik. [total] dibekukan karena keranjang langsung
/// dikosongkan begitu transaksi tersimpan.
class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({super.key, required this.total});

  final int total;

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  final _cash = TextEditingController();
  final _reference = TextEditingController();
  bool _isCash = true;
  int? _received;
  bool _busy = false;

  /// Alasan transaksi ditolak; tetap tampil sampai dicoba lagi.
  String? _error;

  @override
  void dispose() {
    _cash.dispose();
    _reference.dispose();
    super.dispose();
  }

  void _pickCash(int amount) {
    FocusScope.of(context).unfocus();
    _cash.text = formatThousands(amount);
    setState(() => _received = amount);
  }

  Future<void> _pay(PaymentInput payment) async {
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
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Pembayaran')),
        body: CenteredBody(
          children: [
            Text('Total',
                textAlign: TextAlign.center, style: text.titleMedium),
            FittedBox(
              fit: BoxFit.scaleDown,
              child:
                  Text(formatRupiah(widget.total), style: text.displayMedium),
            ),
            const SizedBox(height: 16),
            SegmentedButton<bool>(
              style: SegmentedButton.styleFrom(
                  minimumSize: const Size(0, 48)),
              segments: const [
                ButtonSegment(value: true, label: Text('Tunai')),
                ButtonSegment(value: false, label: Text('QRIS')),
              ],
              selected: {_isCash},
              onSelectionChanged: _busy
                  ? null
                  : (selected) => setState(() => _isCash = selected.first),
            ),
            const SizedBox(height: 16),
            if (_isCash) ..._cashForm(text) else ..._qrisForm(),
          ],
        ),
      ),
    );
  }

  /// Tepat di atas tombol yang baru ditekan, supaya pasti terlihat.
  List<Widget> _errorCard() {
    final error = _error;
    if (error == null) return const [];
    final colors = Theme.of(context).colorScheme;
    return [
      Card(
        margin: EdgeInsets.zero,
        color: colors.errorContainer,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(error,
                    style: TextStyle(color: colors.onErrorContainer)),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => popIfCurrent(context),
                style: OutlinedButton.styleFrom(
                    foregroundColor: colors.onErrorContainer,
                    minimumSize: const Size.fromHeight(48)),
                child: const Text('Kembali ke pesanan'),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
    ];
  }

  List<Widget> _cashForm(TextTheme text) {
    final received = _received;
    final change = received == null ? null : received - widget.total;
    return [
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final amount in quickCashOptions(widget.total))
            OutlinedButton(
              onPressed: _busy ? null : () => _pickCash(amount),
              style: OutlinedButton.styleFrom(minimumSize: const Size(96, 52)),
              child: Text(
                  amount == widget.total ? 'Uang pas' : formatRupiah(amount)),
            ),
        ],
      ),
      const SizedBox(height: 16),
      MoneyField(
        label: 'Uang diterima',
        controller: _cash,
        // Keyboard baru muncul bila diketuk, supaya tombol pecahan terlihat.
        autofocus: false,
        enabled: !_busy,
        // Kembalian dan tombol Selesai ikut terlihat di atas keyboard.
        scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 160),
        onChanged: (value) => setState(() => _received = value),
      ),
      const SizedBox(height: 16),
      Text(
        change == null
            ? 'Pilih atau ketik uang diterima.'
            : change < 0
                ? 'Kurang ${formatRupiah(-change)}'
                : 'Kembalian ${formatRupiah(change)}',
        textAlign: TextAlign.center,
        style: change == null
            ? null
            : text.headlineSmall?.copyWith(
                color:
                    change < 0 ? Theme.of(context).colorScheme.error : null),
      ),
      const SizedBox(height: 16),
      ..._errorCard(),
      FilledButton(
        onPressed: _busy || received == null || received < widget.total
            ? null
            : () => _pay(PaymentInput.cash(received)),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
        child: const Text('Selesai'),
      ),
    ];
  }

  List<Widget> _qrisForm() => [
        Text('1. Minta pembeli memindai QRIS toko.\n'
            '2. Periksa notifikasi pembayaran masuk dengan nominal yang sama, '
            '${formatRupiah(widget.total)}.\n'
            '3. Setelah uangnya masuk, tekan Sudah dibayar.'),
        const SizedBox(height: 16),
        TextField(
          controller: _reference,
          enabled: !_busy,
          maxLength: 40,
          decoration: const InputDecoration(
            labelText: 'Nomor referensi (boleh kosong)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 16),
        ..._errorCard(),
        FilledButton(
          onPressed: _busy
              ? null
              : () => _pay(PaymentInput.qris(reference: _reference.text)),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          child: const Text('Sudah dibayar'),
        ),
      ];
}
