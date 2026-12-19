import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/time.dart';
import '../../data/repositories/sales_repository.dart';
import '../cashier/receipt_card.dart';
import '../cashier/receipt_text.dart';
import 'sale_detail_screen.dart';

/// Satu transaksi di daftar; ketuk untuk membuka struknya.
class SaleTile extends StatelessWidget {
  const SaleTile({
    super.key,
    required this.summary,
    required this.businessDate,
    required this.showCashier,
  });

  final SaleSummary summary;

  /// Tanggal daftarnya. Transaksi dari tanggal lain menampilkan tanggalnya.
  final String businessDate;
  final bool showCashier;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final sale = summary.sale;
    final voided = summary.isVoided;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => SaleDetailScreen(saleId: sale.id))),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(sale.receiptNo, style: text.titleMedium),
                    Text([
                      sale.businessDate == businessDate
                          ? formatTimeWib(sale.createdAt)
                          : formatDateTimeWib(sale.createdAt),
                      if (showCashier) summary.cashierName,
                      paymentMethodLabel(summary.payment.method),
                      if (!voided) 'Selesai',
                    ].join(' · ')),
                    if (voided) ...[
                      const SizedBox(height: 4),
                      const VoidedLabel(),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    formatRupiah(sale.total),
                    style: text.titleMedium?.copyWith(
                        decoration:
                            voided ? TextDecoration.lineThrough : null),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
