import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/format.dart';
import '../../core/time.dart';
import '../../core/widgets/centered_body.dart';
import '../../data/repositories/sales_repository.dart';
import '../shifts/shift_widgets.dart';
import 'receipt_text.dart';

/// Struk di layar, setelah bayar maupun dari riwayat.
class ReceiptCard extends StatelessWidget {
  const ReceiptCard({super.key, required this.receipt});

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
    final voided = receipt.voided;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(receipt.storeName,
                textAlign: TextAlign.center, style: text.titleLarge),
            const SizedBox(height: 8),
            if (voided != null) ...[
              _VoidedInfo(voided: voided),
              const SizedBox(height: 8),
            ],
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

class _VoidedInfo extends StatelessWidget {
  const _VoidedInfo({required this.voided});

  final ReceiptVoid voided;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Center(child: VoidedLabel()),
        const SizedBox(height: 8),
        Text('Alasan: ${voided.reason}'),
        Text('Dibatalkan: ${formatDateTimeWib(voided.at)} WIB'),
        Text('Disetujui: ${voided.approvedBy}'),
      ],
    );
  }
}

/// Tanda transaksi yang divoid.
class VoidedLabel extends StatelessWidget {
  const VoidedLabel({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 2),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Text(
          'DIBATALKAN',
          style: TextStyle(color: color, fontWeight: FontWeight.bold),
        ),
      ),
    );
  }
}

class ShareReceiptButton extends StatelessWidget {
  const ShareReceiptButton({super.key, required this.receipt});

  final Receipt receipt;

  Future<void> _share(BuildContext context) async {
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
  Widget build(BuildContext context) {
    return FilledButton.tonalIcon(
      onPressed: () => _share(context),
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
      icon: const Icon(Icons.share),
      label: const Text('Bagikan ke WhatsApp'),
    );
  }
}
