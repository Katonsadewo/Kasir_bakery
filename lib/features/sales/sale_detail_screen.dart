import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/info_card.dart';
import '../../core/widgets/load_error.dart';
import '../../data/providers.dart';
import '../../data/repositories/device_repository.dart';
import '../../data/repositories/sales_repository.dart';
import '../cashier/receipt_card.dart';
import 'void_sale_screen.dart';

/// Struk dari riwayat atau laporan: bagikan ulang atau batalkan.
class SaleDetailScreen extends ConsumerWidget {
  const SaleDetailScreen({super.key, required this.saleId});

  final String saleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(deviceRoleProvider).valueOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('Detail transaksi')),
      body: CenteredBody(
        children: [
          ref.watch(receiptProvider(saleId)).when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => LoadError(
                    error: e,
                    onRetry: () => ref.invalidate(receiptProvider(saleId))),
                data: (receipt) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_mustRefundCash(receipt.summary)) ...[
                      InfoCard('Kembalikan uang tunai '
                          '${formatRupiah(receipt.payment.amount)} ke pembeli.'),
                      const SizedBox(height: 8),
                    ],
                    ReceiptCard(receipt: receipt),
                    const SizedBox(height: 16),
                    ShareReceiptButton(receipt: receipt),
                    const SizedBox(height: 12),
                    _VoidAction(
                      summary: receipt.summary,
                      role: role,
                      onVoid: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                              builder: (_) =>
                                  VoidSaleScreen(summary: receipt.summary))),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  /// Hanya selama shiftnya terbuka; setelah itu kasnya sudah dihitung.
  bool _mustRefundCash(SaleSummary summary) =>
      summary.isVoided &&
      summary.isShiftOpen &&
      summary.payment.method == 'cash';
}

/// Tombol batalkan, atau alasan singkat kenapa tidak bisa.
class _VoidAction extends StatelessWidget {
  const _VoidAction({
    required this.summary,
    required this.role,
    required this.onVoid,
  });

  final SaleSummary summary;

  /// Null selama masih dimuat.
  final DeviceRole? role;
  final VoidCallback onVoid;

  @override
  Widget build(BuildContext context) {
    if (summary.isVoided || role == null) return const SizedBox.shrink();
    if (!summary.canVoid || role != DeviceRole.cashier) {
      return Text(
        summary.canVoid
            ? 'Pembatalan hanya bisa dilakukan di perangkat kasir.'
            : 'Shift transaksi ini sudah ditutup, jadi tidak bisa dibatalkan.',
        textAlign: TextAlign.center,
      );
    }
    return OutlinedButton.icon(
      onPressed: onVoid,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        foregroundColor: Theme.of(context).colorScheme.error,
      ),
      icon: const Icon(Icons.cancel_outlined),
      label: const Text('Batalkan transaksi'),
    );
  }
}
