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
import 'shift_closed_screen.dart';
import 'shift_widgets.dart';

/// Kasir menghitung uang dan sisa stok. Kas dan stok menurut aplikasi baru
/// tampil di [ShiftClosedScreen] setelah tersimpan, supaya hitungannya jujur
/// dan tidak sekadar menyalin angka aplikasi.
class CloseShiftScreen extends ConsumerStatefulWidget {
  const CloseShiftScreen({super.key, required this.openShift});

  final ShiftWithUser openShift;

  @override
  ConsumerState<CloseShiftScreen> createState() => _CloseShiftScreenState();
}

class _CloseShiftScreenState extends ConsumerState<CloseShiftScreen> {
  final _cash = TextEditingController();
  int? _countedCash;

  /// Isian sisa per id stok. Disimpan di sini supaya tidak hilang saat
  /// daftarnya dimuat ulang.
  final _leftovers = <String, TextEditingController>{};
  bool _busy = false;

  late final _itemsProvider =
      stockItemsToCountProvider(widget.openShift.shift.id);

  @override
  void dispose() {
    _cash.dispose();
    for (final input in _leftovers.values) {
      input.dispose();
    }
    super.dispose();
  }

  TextEditingController _inputOf(String stockItemId) =>
      _leftovers.putIfAbsent(stockItemId, TextEditingController.new);

  /// Null bila belum diisi; 0 berarti habis.
  int? _leftoverOf(String stockItemId) =>
      int.tryParse(_leftovers[stockItemId]?.text ?? '');

  bool get _hasInput =>
      _countedCash != null ||
      _leftovers.values.any((input) => input.text.isNotEmpty);

  Future<void> _close(int counted, List<StockItemName> items,
      Map<String, int> leftovers) async {
    final user = ref.read(sessionProvider);
    if (user == null) return;
    final repository = ref.read(shiftRepositoryProvider);
    final shiftId = widget.openShift.shift.id;

    FocusScope.of(context).unfocus();
    setState(() => _busy = true);
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => _ConfirmCloseDialog(
          countedCash: counted,
          leftovers: {
            for (final item in items) item.name: leftovers[item.stockItemId]!,
          },
        ),
      );
      if (confirmed == true && mounted) {
        final summary = await repository.summaryOf(shiftId);
        final closed = await repository.closeShift(
            actor: user,
            shiftId: shiftId,
            countedCash: counted,
            leftovers: leftovers);
        if (mounted) {
          replaceIfCurrent(
              context, ShiftClosedScreen(closed: closed, summary: summary));
        }
        return;
      }
    } catch (e) {
      if (mounted) {
        // Mungkin ditolak karena daftar stoknya sudah berubah.
        ref.invalidate(_itemsProvider);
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
    final state = ref.watch(_itemsProvider);
    final items = state.valueOrNull;
    if (state.hasError && !state.isLoading) {
      return LoadError(
          error: state.error!, onRetry: () => ref.invalidate(_itemsProvider));
    }
    if (items == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return LeftoverForm(
      items: items,
      inputOf: _inputOf,
      enabled: !_busy,
      onChanged: () => setState(() {}),
    );
  }

  Widget _nextButton() {
    final state = ref.watch(_itemsProvider);
    final items = state.isLoading || state.hasError ? null : state.value;
    final counted = _countedCash;
    final leftovers = {
      for (final item in items ?? const <StockItemName>[])
        if (_leftoverOf(item.stockItemId) case final qty?)
          item.stockItemId: qty,
    };
    final missing = items == null ? 0 : items.length - leftovers.length;
    final ready =
        !_busy && items != null && counted != null && missing == 0;
    return BottomAction(
      label: 'Lanjut',
      note: missing > 0
          ? 'Sisa stok: $missing dari ${items!.length} belum diisi.'
          : counted == null
              ? 'Uang di laci belum diisi.'
              : null,
      onPressed: ready ? () => _close(counted, items, leftovers) : null,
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
    required this.countedCash,
    required this.leftovers,
  });

  final int countedCash;

  /// Nama stok -> sisa yang dihitung.
  final Map<String, int> leftovers;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tutup shift ini?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AmountRow('Uang di laci', formatRupiah(countedCash)),
            for (final MapEntry(key: name, value: qty) in leftovers.entries)
              AmountRow('Sisa $name', '$qty pcs'),
            const SizedBox(height: 12),
            const Text('Pastikan hitungannya benar. Selisihnya tampil setelah '
                'ditutup, dan shift tidak bisa dibuka lagi.'),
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
