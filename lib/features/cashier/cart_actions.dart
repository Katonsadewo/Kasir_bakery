import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/format.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../data/providers.dart';

/// Menunggu [change] dan menampilkan pesan bila ditolak.
Future<void> showErrors(BuildContext context, Future<void> change) async {
  try {
    await change;
  } catch (e) {
    if (context.mounted) showMessage(context, messageOf(e));
  }
}

/// Mengosongkan keranjang setelah dikonfirmasi.
Future<void> confirmClearCart(BuildContext context, WidgetRef ref) async {
  final cart = ref.read(cartProvider).valueOrNull;
  if (cart == null || cart.isEmpty) return;
  final confirmed = await askConfirm(
    context,
    title: 'Kosongkan pesanan?',
    message: '${cart.pieces} pcs (${formatRupiah(cart.total)}) akan dihapus '
        'dari pesanan. Ini tidak bisa dibatalkan.',
    action: 'Kosongkan',
  );
  if (!confirmed || !context.mounted) return;
  await showErrors(context, ref.read(cartProvider.notifier).clear());
}
