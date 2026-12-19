import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/format.dart';
import '../../core/navigation.dart';
import '../../core/widgets/centered_body.dart';
import '../../data/providers.dart';
import '../../data/repositories/sales_repository.dart';
import '../auth/owner_approval_screen.dart';

/// Alasan pembatalan, lalu persetujuan owner. Menutup sendiri setelah
/// berhasil, kembali ke detail yang sudah bertanda DIBATALKAN.
class VoidSaleScreen extends ConsumerStatefulWidget {
  const VoidSaleScreen({super.key, required this.summary});

  final SaleSummary summary;

  @override
  ConsumerState<VoidSaleScreen> createState() => _VoidSaleScreenState();
}

class _VoidSaleScreenState extends ConsumerState<VoidSaleScreen> {
  static const _quickReasons = [
    'Salah input',
    'Pembeli batal',
    'Salah cara bayar',
    'Pesanan dobel',
  ];

  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    final actor = ref.read(sessionProvider);
    if (actor == null) return;
    final sales = ref.read(salesRepositoryProvider);
    final sale = widget.summary.sale;
    final reason = _reason.text.trim();
    FocusScope.of(context).unfocus();
    final approved = await askOwnerApproval(
      context,
      request: 'Membatalkan transaksi ${sale.receiptNo}, '
          'total ${formatRupiah(sale.total)}. Alasan: $reason',
      onApprove: (owner, pin) => sales.voidSale(
        actor: actor,
        saleId: sale.id,
        ownerId: owner.id,
        pin: pin,
        reason: reason,
      ),
    );
    if (approved && mounted) popIfCurrent(context);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final SaleSummary(:sale, :payment) = widget.summary;
    return Scaffold(
      appBar: AppBar(title: const Text('Batalkan transaksi')),
      body: CenteredBody(
        children: [
          Text(sale.receiptNo, style: text.titleMedium),
          Text('Total ${formatRupiah(sale.total)}', style: text.titleLarge),
          const SizedBox(height: 8),
          const Text('Stoknya akan kembali. Transaksi yang sudah dibatalkan '
              'tidak bisa dipulihkan.'),
          if (payment.method == 'cash') ...[
            const SizedBox(height: 8),
            Text('Uang tunai ${formatRupiah(payment.amount)} harus '
                'dikembalikan ke pembeli.'),
          ],
          const SizedBox(height: 24),
          Text('Kenapa dibatalkan?', style: text.titleMedium),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final reason in _quickReasons)
                ChoiceChip(
                  label: Text(reason),
                  materialTapTargetSize: MaterialTapTargetSize.padded,
                  selected: _reason.text == reason,
                  onSelected: (_) => setState(() => _reason.text = reason),
                ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            maxLength: 100,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Alasan (wajib)',
              helperText: 'Pilih di atas atau ketik sendiri.',
              helperMaxLines: 2,
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _reason.text.trim().isEmpty ? null : _next,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            child: const Text('Lanjut ke PIN owner'),
          ),
        ],
      ),
    );
  }
}
