import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/navigation.dart';
import '../../core/theme.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/error_card.dart';
import '../../core/widgets/qty_stepper.dart';
import '../../core/widgets/text_dialog.dart';
import '../../data/providers.dart';
import '../../domain/cart.dart';
import 'bundle_picker_screen.dart';
import 'cart_actions.dart';
import 'payment_screen.dart';

/// Isi pesanan: panel kanan di tablet, atau lembar dari bawah di HP.
class CartPanel extends ConsumerWidget {
  const CartPanel({super.key, this.isSheet = false});

  final bool isSheet;

  static const _side = 16.0;

  Future<void> _editNote(
      BuildContext context, WidgetRef ref, String current) async {
    final note = await askText(
      context,
      title: 'Catatan pesanan',
      initial: current,
      maxLength: 100,
      hint: 'Misal: dibungkus terpisah',
    );
    if (note == null || !context.mounted) return;
    await showErrors(context, ref.read(cartProvider.notifier).setNote(note));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    final cart = ref.watch(cartProvider).valueOrNull ?? const Cart(id: '');

    // Scaffold sendiri supaya pesan tampil di panel ini, di atas tombol Bayar.
    return ScaffoldMessenger(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        resizeToAvoidBottomInset: false,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          backgroundColor: Colors.transparent,
          toolbarHeight: 72,
          titleSpacing: _side,
          title: const Text('Pesanan'),
          actions: [
            if (isSheet)
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                style: AppButtons.second.copyWith(
                    shape: const WidgetStatePropertyAll(StadiumBorder())),
                child: const Text('Tutup'),
              ),
            const SizedBox(width: _side),
          ],
        ),
        body: Builder(
          builder: (context) => cart.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: Text('Pesanan masih kosong. Ketuk rasa di menu '
                        'untuk menambah.', textAlign: TextAlign.center),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(_side, 0, _side, 16),
                  children: [
                    const _ProblemCard(),
                    for (final line in cart.lines)
                      _CartLineRow(key: ValueKey(line.id), line: line),
                    const SizedBox(height: 8),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.edit_note),
                      title: Text(cart.note.isEmpty
                          ? 'Tambah catatan'
                          : 'Catatan: ${cart.note}'),
                      onTap: () => _editNote(context, ref, cart.note),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: () => confirmClearCart(context, ref),
                        style: TextButton.styleFrom(
                            padding: const EdgeInsets.only(right: 12)),
                        icon: const Icon(Icons.delete_sweep_outlined),
                        label: const Text('Kosongkan'),
                      ),
                    ),
                  ],
                ),
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(_side, 12, _side, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Total · ${cart.pieces} pcs', style: text.bodyLarge),
                  Text(formatRupiah(cart.total),
                      style: isSheet ? text.headlineMedium : text.headlineLarge),
                ],
              ),
              const SizedBox(height: 12),
              PayButton(closeSheet: isSheet),
            ],
          ),
        ),
      ),
    );
  }
}

/// Selalu menampilkan total. Mati bila pesanan kosong atau pasti ditolak.
class PayButton extends ConsumerWidget {
  const PayButton({super.key, this.closeSheet = false});

  /// Tutup lembar keranjang dulu, supaya dari struk langsung kembali ke menu.
  final bool closeSheet;

  Future<void> _pay(BuildContext context, WidgetRef ref) async {
    // Ketukan terakhir mungkin masih disimpan; totalnya harus ikut.
    await ref.read(cartProvider.notifier).settled();
    // Bisa terkunci selagi menunggu; jangan buka di atas layar login.
    if (!context.mounted || !isCurrentScreen(context)) return;
    final cart = ref.read(cartProvider).valueOrNull;
    if (cart == null || cart.isEmpty) return;
    final navigator = Navigator.of(context);
    if (closeSheet) navigator.pop();
    navigator.push(MaterialPageRoute<void>(
        builder: (_) =>
            PaymentScreen(total: cart.total, pieces: cart.pieces)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cart = ref.watch(cartProvider).valueOrNull;
    final canPay = cart != null &&
        !cart.isEmpty &&
        ref.watch(cartProblemsProvider).isEmpty;
    return FilledButton(
      onPressed: canPay ? () => _pay(context, ref) : null,
      style: AppButtons.main,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('Bayar ${formatRupiah(cart?.total ?? 0)}'),
      ),
    );
  }
}

/// Alasan pesanan belum bisa dibayar, dengan tombol untuk harga
/// lama dan rasa yang pindah.
class _ProblemCard extends ConsumerWidget {
  const _ProblemCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final problems = ref.watch(cartProblemsProvider);
    if (problems.isEmpty) return const SizedBox.shrink();
    return ErrorCard(
      ['Belum bisa dibayar:', ...problems].join('\n'),
      action: ref.watch(cartOutdatedProvider)
          ? FilledButton(
              onPressed: () => showErrors(
                  context, ref.read(cartProvider.notifier).updateToMenu()),
              child: const Text('Perbarui pesanan'),
            )
          : null,
    );
  }
}

class _CartLineRow extends ConsumerWidget {
  const _CartLineRow({super.key, required this.line});

  final CartLine line;

  void _editBundle(BuildContext context, WidgetRef ref) {
    final menu = ref.read(menuProvider).valueOrNull;
    final bundle =
        menu?.bundles.where((b) => b.product.id == line.productId).firstOrNull;
    if (menu == null || bundle == null) {
      showMessage(context, '${line.title} sudah tidak dijual.');
      return;
    }
    Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) =>
            BundlePickerScreen(menu: menu, bundle: bundle, line: line)));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = Theme.of(context).colorScheme;
    final notifier = ref.read(cartProvider.notifier);
    return Dismissible(
      key: ValueKey(line.id),
      direction: DismissDirection.endToStart,
      // Barisnya hilang karena keranjang berubah, bukan oleh Dismissible.
      // Bila gagal dihapus, baris bergeser kembali.
      confirmDismiss: (_) async {
        await showErrors(context, notifier.removeLine(line.id));
        return false;
      },
      background: Container(
        color: colors.errorContainer,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Icon(Icons.delete_outline, color: colors.onErrorContainer),
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          border: Border(
              bottom: BorderSide(color: AppColors.lineSoft, width: 1.5)),
        ),
        child: line.isBundle
            ? _bundleRow(context, ref, notifier)
            : _singleRow(context, ref, notifier),
      ),
    );
  }

  Widget _singleRow(BuildContext context, WidgetRef ref, CartNotifier notifier) {
    final stock = ref.watch(availabilityProvider(null));
    final canAdd = stock != null &&
        stock.flavorBlock(line.flavors.single.flavorId) == null;
    return Row(
      children: [
        Expanded(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(line.title),
            subtitle: Text(formatRupiah(line.total)),
          ),
        ),
        QtyStepper(
          name: line.title,
          qty: line.qty,
          onRemove: () =>
              showErrors(context, notifier.changeLineQty(line.id, -1)),
          onAdd: canAdd
              ? () => showErrors(context, notifier.changeLineQty(line.id, 1))
              : null,
        ),
      ],
    );
  }

  Widget _bundleRow(BuildContext context, WidgetRef ref, CartNotifier notifier) {
    return Row(
      children: [
        Expanded(
          child: ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(line.title),
            subtitle: Text([
              formatRupiah(line.total),
              for (final f in line.flavors) '${f.qty}x ${f.name}',
              'Ketuk untuk ubah rasa',
            ].join('\n')),
            onTap: () => _editBundle(context, ref),
          ),
        ),
        IconButton(
          style: IconButton.styleFrom(
              fixedSize: const Size.square(48),
              backgroundColor: AppColors.pinkSoft),
          tooltip: 'Hapus ${line.title}',
          onPressed: () => showErrors(context, notifier.removeLine(line.id)),
          icon: const Icon(Icons.delete_outline),
        ),
      ],
    );
  }
}
