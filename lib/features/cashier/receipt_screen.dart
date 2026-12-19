import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_exception.dart';
import '../../core/format.dart';
import '../../core/time.dart';
import '../../core/widgets/centered_body.dart';
import '../../data/providers.dart';
import '../../data/repositories/sales_repository.dart';
import '../shifts/shift_widgets.dart';
import 'receipt_text.dart';

/// Struk setelah pembayaran berhasil.
class ReceiptScreen extends ConsumerWidget {
  const ReceiptScreen({super.key, required this.saleId});

  final String saleId;

  Future<void> _share(BuildContext context, Receipt receipt) async {
    try {
      await SharePlus.instance.share(ShareParams(text: receiptText(receipt)));
    } catch (_) {
      if (context.mounted) {
        showMessage(context,
            'Struk gagal dibagikan. Transaksi sudah tersimpan, coba lagi.');
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receipt = ref.watch(receiptProvider(saleId));
    final buttonStyle =
        FilledButton.styleFrom(minimumSize: const Size.fromHeight(56));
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
                _ReceiptCard(receipt: data),
                const SizedBox(height: 16),
                FilledButton.tonalIcon(
                  onPressed: () => _share(context, data),
                  style: buttonStyle,
                  icon: const Icon(Icons.share),
                  label: const Text('Bagikan ke WhatsApp'),
                ),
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
          style: buttonStyle,
          child: const Text('Transaksi baru'),
        ),
      ),
    );
  }
}

class _ReceiptCard extends StatelessWidget {
  const _ReceiptCard({required this.receipt});

  final Receipt receipt;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sale = receipt.sale;
    final payment = receipt.payment;
    final note = sale.note;
    final received = payment.cashReceived;
    final change = payment.changeAmount;
    final reference = payment.reference;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(receipt.storeName,
                textAlign: TextAlign.center, style: text.titleLarge),
            const SizedBox(height: 8),
            Text('No. ${sale.receiptNo}'),
            Text('${formatDateTimeWib(sale.createdAt)} WIB'),
            Text('Kasir: ${receipt.cashierName}'),
            const Divider(),
            for (final line in receipt.items) ...[
              AmountRow('${line.item.qty}x ${receiptItemTitle(line)}',
                  formatRupiah(line.item.lineTotal)),
              if (line.isBundle)
                for (final f in line.flavors)
                  Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: Text('${f.qty}x ${f.flavorName}'),
                  ),
            ],
            if (note != null) ...[
              const SizedBox(height: 8),
              Text('Catatan: $note'),
            ],
            const Divider(),
            AmountRow('Total', formatRupiah(sale.total), bold: true),
            AmountRow('Bayar', paymentMethodLabel(payment.method)),
            if (received != null)
              AmountRow('Uang diterima', formatRupiah(received)),
            if (change != null)
              AmountRow('Kembalian', formatRupiah(change), bold: true),
            if (reference != null) Text('Referensi: $reference'),
          ],
        ),
      ),
    );
  }
}
