import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_exception.dart';
import '../../core/format.dart';
import '../../core/navigation.dart';
import '../../core/time.dart';
import '../../core/widgets/bottom_action.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/load_error.dart';
import '../../core/widgets/money_field.dart';
import '../../data/providers.dart';
import '../../data/repositories/shift_repository.dart';
import '../../data/repositories/stock_repository.dart';
import '../../domain/cart.dart';
import '../cashier/cart_actions.dart';
import 'leftover_form.dart';
import 'shift_widgets.dart';

/// Kasir menghitung uang dan sisa donat dulu; kas yang diharapkan baru tampil
/// di konfirmasi dan sisa menurut aplikasi tidak ditampilkan, supaya
/// hitungannya jujur dan tidak sekadar menyalin angka aplikasi.
class CloseShiftScreen extends ConsumerStatefulWidget {
  const CloseShiftScreen({super.key, required this.openShift});

  final ShiftWithUser openShift;

  @override
  ConsumerState<CloseShiftScreen> createState() => _CloseShiftScreenState();
}

class _CloseShiftScreenState extends ConsumerState<CloseShiftScreen> {
  final _cash = TextEditingController();
  int? _countedCash;

  /// Isian sisa per id rasa. Disimpan di sini supaya tidak hilang saat daftar
  /// rasanya dimuat ulang.
  final _leftovers = <String, TextEditingController>{};
  bool _busy = false;

  late final _flavorsProvider =
      flavorsToCountProvider(widget.openShift.shift.id);

  @override
  void dispose() {
    _cash.dispose();
    for (final input in _leftovers.values) {
      input.dispose();
    }
    super.dispose();
  }

  TextEditingController _inputOf(String flavorId) =>
      _leftovers.putIfAbsent(flavorId, TextEditingController.new);

  /// Null bila belum diisi; 0 berarti habis.
  int? _leftoverOf(String flavorId) =>
      int.tryParse(_leftovers[flavorId]?.text ?? '');

  bool get _hasInput =>
      _countedCash != null ||
      _leftovers.values.any((input) => input.text.isNotEmpty);

  Future<void> _close(int counted, Map<String, int> leftovers) async {
    final user = ref.read(sessionProvider);
    if (user == null) return;
    final repository = ref.read(shiftRepositoryProvider);
    final shiftId = widget.openShift.shift.id;

    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final summary = await repository.summaryOf(shiftId);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => _ConfirmCloseDialog(
            summary: summary, countedCash: counted, leftovers: leftovers),
      );
      if (confirmed == true && mounted) {
        await repository.closeShift(
            actor: user,
            shiftId: shiftId,
            countedCash: counted,
            leftovers: leftovers);
        if (mounted) popIfCurrent(context);
        return;
      }
    } catch (e) {
      if (mounted) {
        // Mungkin ditolak karena daftar rasanya sudah berubah.
        ref.invalidate(_flavorsProvider);
        showMessage(context, messageOf(e));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _confirmLeave() async {
    final leave = await askConfirm(
      context,
      title: 'Keluar tanpa menutup shift?',
      message: 'Hitungan yang sudah diisi akan hilang. Shift tetap terbuka.',
      action: 'Keluar',
    );
    if (leave && mounted) popIfCurrent(context);
  }

  @override
  Widget build(BuildContext context) {
    final open = widget.openShift;
    final cartState = ref.watch(cartProvider);
    final cart = cartState.valueOrNull;
    final hasUnpaidOrder = cart != null && !cart.isEmpty;
    final cartLoading = cart == null && cartState.isLoading;
    return PopScope(
      canPop: !_hasInput && !_busy,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Tutup shift')),
        body: CenteredBody(
          children: [
            Text('Shift ${open.user.name}',
                style: Theme.of(context).textTheme.titleLarge),
            Text('Dibuka ${formatDateTimeWib(open.shift.openedAt)}'),
            const SizedBox(height: 24),
            if (cartLoading)
              const Center(child: CircularProgressIndicator())
            else if (hasUnpaidOrder)
              _UnpaidOrder(
                  cart: cart, onClear: () => confirmClearCart(context, ref))
            else ...[
              MoneyField(
                label: 'Uang di laci sekarang',
                helperText: 'Hitung semua uang tunai, termasuk modal awal.',
                controller: _cash,
                enabled: !_busy,
                onChanged: (value) => setState(() => _countedCash = value),
              ),
              const SizedBox(height: 24),
              _leftoverSection(),
            ],
          ],
        ),
        bottomNavigationBar:
            cartLoading || hasUnpaidOrder ? null : _nextButton(),
      ),
    );
  }

  Widget _leftoverSection() {
    final state = ref.watch(_flavorsProvider);
    final flavors = state.valueOrNull;
    if (state.hasError && !state.isLoading) {
      return LoadError(
          error: state.error!, onRetry: () => ref.invalidate(_flavorsProvider));
    }
    if (flavors == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return LeftoverForm(
      businessDate: businessDateOf(widget.openShift.shift.openedAt),
      flavors: flavors,
      inputOf: _inputOf,
      enabled: !_busy,
      onChanged: () => setState(() {}),
    );
  }

  Widget _nextButton() {
    final state = ref.watch(_flavorsProvider);
    final flavors = state.isLoading || state.hasError ? null : state.value;
    final counted = _countedCash;
    final leftovers = {
      for (final f in flavors ?? const <FlavorName>[])
        if (_leftoverOf(f.flavorId) case final qty?) f.flavorId: qty,
    };
    final missing = flavors == null ? 0 : flavors.length - leftovers.length;
    final ready =
        !_busy && flavors != null && counted != null && missing == 0;
    return BottomAction(
      label: 'Lanjut',
      note: missing > 0
          ? 'Sisa donat: $missing dari ${flavors!.length} rasa belum diisi.'
          : counted == null
              ? 'Uang di laci belum diisi.'
              : null,
      onPressed: ready ? () => _close(counted, leftovers) : null,
    );
  }
}

/// Menggantikan isian hitung kas selama masih ada pesanan belum dibayar.
class _UnpaidOrder extends StatelessWidget {
  const _UnpaidOrder({required this.cart, required this.onClear});

  final Cart cart;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Masih ada pesanan belum dibayar '
          '(${cart.pieces} pcs, ${formatRupiah(cart.total)}).',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        const Text('Selesaikan pembayarannya di layar kasir, atau kosongkan '
            'pesanan supaya shift bisa ditutup.'),
        const SizedBox(height: 24),
        FilledButton.tonal(
          onPressed: onClear,
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          child: const Text('Kosongkan pesanan'),
        ),
      ],
    );
  }
}

class _ConfirmCloseDialog extends StatelessWidget {
  const _ConfirmCloseDialog({
    required this.summary,
    required this.countedCash,
    required this.leftovers,
  });

  final ShiftSummary summary;
  final int countedCash;
  final Map<String, int> leftovers;

  @override
  Widget build(BuildContext context) {
    final difference = countedCash - summary.expectedCash;
    return AlertDialog(
      title: const Text('Tutup shift ini?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AmountRow('Transaksi', '${summary.saleCount}'),
            AmountRow('Penjualan QRIS', formatRupiah(summary.qrisSales)),
            AmountRow('Penjualan tunai', formatRupiah(summary.cashSales)),
            AmountRow('Modal awal', formatRupiah(summary.openingCash)),
            const Divider(),
            AmountRow('Kas seharusnya', formatRupiah(summary.expectedCash)),
            AmountRow('Hitungan kamu', formatRupiah(countedCash)),
            AmountRow(
              'Selisih',
              differenceLabel(difference),
              bold: true,
              color: difference == 0 ? null : Theme.of(context).colorScheme.error,
            ),
            if (leftovers.isNotEmpty)
              AmountRow('Sisa donat',
                  '${leftovers.values.fold(0, (sum, qty) => sum + qty)} pcs'),
            const SizedBox(height: 12),
            const Text('Shift yang sudah ditutup tidak bisa dibuka lagi.'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Hitung ulang'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Tutup shift'),
        ),
      ],
    );
  }
}
