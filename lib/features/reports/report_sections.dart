import 'package:material_ui/material_ui.dart';

import '../../core/breakpoints.dart';
import '../../core/format.dart';
import '../../data/repositories/report_repository.dart';
import '../sales/sale_tile.dart';
import '../shifts/shift_widgets.dart';

/// Isi laporan: satu kolom di HP, dua kolom di tablet. Bagian yang kosong
/// tidak ditampilkan.
class ReportBody extends StatelessWidget {
  const ReportBody({super.key, required this.report, required this.notices});

  final DailyReport report;

  /// Keterangan di atas angka, misal shift masih terbuka.
  final List<Widget> notices;

  bool get _isEmpty =>
      report.saleCount == 0 && report.voided.isEmpty && report.stock.isEmpty;

  @override
  Widget build(BuildContext context) {
    final money = [
      _Section(
        title: 'Penjualan',
        children: [
          AmountRow('Total', formatRupiah(report.total), bold: true),
          AmountRow('Transaksi', '${report.saleCount}'),
        ],
      ),
      if (report.methods.isNotEmpty)
        _Section(
          title: 'Per cara bayar',
          children: [
            for (final m in report.methods)
              AmountRow('${paymentMethodLabel(m.method)} (${m.count} transaksi)',
                  formatRupiah(m.total)),
          ],
        ),
      if (report.cashiers.isNotEmpty)
        _Section(
          title: 'Per kasir',
          children: [
            for (final c in report.cashiers)
              AmountRow(
                  '${c.name} (${c.count} transaksi)', formatRupiah(c.total)),
          ],
        ),
      if (report.voided.isNotEmpty) _VoidedSection(report: report),
    ];
    final goods = [
      if (report.products.isNotEmpty)
        _Section(
          title: 'Per jenis dan paket',
          children: [
            for (final p in report.products)
              AmountRow('${p.qty}x ${p.name}', formatRupiah(p.total)),
          ],
        ),
      if (report.flavors.isNotEmpty)
        _Section(
          title: 'Per rasa',
          note: 'Termasuk rasa di dalam paket.',
          children: [
            for (final f in report.flavors) AmountRow(f.name, '${f.qty} pcs'),
          ],
        ),
      if (report.stock.isNotEmpty)
        _Section(
          title: 'Stok',
          note: report.hasOldStockDays
              ? 'Tanggal ini dari sebelum stok terbawa ke hari berikutnya, '
                  'jadi sisa kemarin dan sisa akhirnya tidak dicatat.'
              : 'Selisih = sisa dihitung dikurangi sisa menurut aplikasi.',
          children: [for (final s in report.stock) _StockRow(stock: s)],
        ),
    ];

    return LayoutBuilder(builder: (context, constraints) {
      final twoColumns = constraints.maxWidth >= twoPaneWidth;
      return SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: twoColumns ? 1100 : 560),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final notice in notices) ...[
                  notice,
                  const SizedBox(height: 8),
                ],
                if (_isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 32),
                    child: Text(
                      'Belum ada penjualan atau stok di tanggal ini.',
                      textAlign: TextAlign.center,
                    ),
                  )
                else if (twoColumns)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _Sections(money)),
                      const SizedBox(width: 16),
                      Expanded(child: _Sections(goods)),
                    ],
                  )
                else
                  _Sections([...money, ...goods]),
              ],
            ),
          ),
        ),
      );
    });
  }
}

class _Sections extends StatelessWidget {
  const _Sections(this.sections);

  final List<Widget> sections;

  @override
  Widget build(BuildContext context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: sections);
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.note});

  final String title;
  final String? note;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final note = this.note;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            if (note != null) Text(note),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      ),
    );
  }
}

/// Transaksi yang divoid; ketuk untuk membuka struknya.
class _VoidedSection extends StatelessWidget {
  const _VoidedSection({required this.report});

  final DailyReport report;

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: 'Dibatalkan',
      note: 'Tidak masuk total penjualan di atas.',
      children: [
        AmountRow('${report.voidedCount} transaksi',
            formatRupiah(report.voidedTotal)),
        for (final summary in report.voided)
          SaleTile(
            summary: summary,
            businessDate: report.businessDate,
            showCashier: true,
          ),
      ],
    );
  }
}

/// Pergerakan satu stok, diringkas supaya banyak stok tetap muat di HP.
class _StockRow extends StatelessWidget {
  const _StockRow({required this.stock});

  final StockReport stock;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final StockReport(:level, :counted, :difference) = stock;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(stock.name, style: theme.textTheme.titleMedium),
              Text('Sisa akhir ${stock.closing ?? '-'}',
                  style: theme.textTheme.titleMedium),
            ],
          ),
          Text('Sisa kemarin ${stock.opening ?? '-'} · '
              'Produksi ${level.produced} · Terjual ${level.sold} · '
              'Dibuang ${level.discarded}'),
          Text('Sisa menurut aplikasi ${stock.expected} · '
              '${counted == null ? 'Belum dihitung' : 'Dihitung $counted'}'),
          if (difference != null)
            Text(
              'Selisih: ${countDifferenceLabel(difference)}',
              style: difference == 0
                  ? null
                  : TextStyle(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.bold),
            ),
        ],
      ),
    );
  }
}
