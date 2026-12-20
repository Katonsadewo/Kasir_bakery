import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/navigation.dart';
import '../../core/widgets/bottom_action.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/info_card.dart';
import '../../data/repositories/shift_repository.dart';
import '../../data/repositories/stock_repository.dart';
import 'shift_widgets.dart';

/// Hasil shift yang baru ditutup: kas dan stok menurut aplikasi dibanding
/// hitungan kasir.
class ShiftClosedScreen extends StatelessWidget {
  const ShiftClosedScreen(
      {super.key, required this.closed, required this.summary});

  final ClosedShift closed;
  final ShiftSummary summary;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final shift = closed.shift;
    final difference = shift.cashDifference ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Shift ditutup')),
      body: CenteredBody(
        children: [
          Text('Kas', style: text.titleLarge),
          AmountRow('Transaksi', '${summary.saleCount}'),
          AmountRow('Penjualan QRIS', formatRupiah(summary.qrisSales)),
          AmountRow('Penjualan tunai', formatRupiah(summary.cashSales)),
          AmountRow('Modal awal', formatRupiah(shift.openingCash)),
          const Divider(),
          AmountRow('Kas seharusnya', formatRupiah(shift.expectedCash ?? 0)),
          AmountRow('Hitungan kamu', formatRupiah(shift.countedCash ?? 0)),
          AmountRow(
            'Selisih kas',
            differenceLabel(difference),
            bold: true,
            color: difference == 0 ? null : Theme.of(context).colorScheme.error,
          ),
          if (closed.stock.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('Stok', style: text.titleLarge),
            for (final count in closed.stock) _CountRow(count),
            const SizedBox(height: 16),
            const InfoCard('Stok sekarang mengikuti hitungan kamu. Besok '
                'mulai dari angka ini.'),
          ],
        ],
      ),
      bottomNavigationBar: BottomAction(
        label: 'Selesai',
        onPressed: () => popIfCurrent(context),
      ),
    );
  }
}

class _CountRow extends StatelessWidget {
  const _CountRow(this.count);

  final StockCount count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(count.name, style: theme.textTheme.titleMedium),
                Text('Aplikasi ${count.expected} · '
                    'Dihitung ${count.counted}'),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Text(
            countDifferenceLabel(count.difference),
            style: theme.textTheme.titleMedium?.copyWith(
                color:
                    count.difference == 0 ? null : theme.colorScheme.error),
          ),
        ],
      ),
    );
  }
}
