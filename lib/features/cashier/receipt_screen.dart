import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/widgets/centered_body.dart';
import '../../data/providers.dart';
import 'receipt_card.dart';

/// Struk setelah pembayaran berhasil.
class ReceiptScreen extends ConsumerWidget {
  const ReceiptScreen({super.key, required this.saleId});

  final String saleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receipt = ref.watch(receiptProvider(saleId));
    return Scaffold(
      appBar: AppBar(title: const Text('Struk')),
      body: CenteredBody(
        children: [
          receipt.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text(
                'Transaksi sudah tersimpan, tetapi struk gagal dibuka. '
                '${messageOf(e)}'),
            data: (data) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ReceiptCard(receipt: data),
                const SizedBox(height: 16),
                ShareReceiptButton(receipt: data),
              ],
            ),
          ),
        ],
      ),
      // Selalu terlihat, sepanjang apa pun struknya.
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
          child: const Text('Transaksi baru'),
        ),
      ),
    );
  }
}
