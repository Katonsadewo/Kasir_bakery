import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_exception.dart';
import '../../core/format.dart';
import '../../core/time.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/money_field.dart';
import '../../data/providers.dart';
import '../../data/repositories/shift_repository.dart';
import 'shift_widgets.dart';

/// Kasir menghitung uang dulu; kas yang diharapkan baru tampil di konfirmasi,
/// supaya hitungannya jujur dan tidak sekadar menyalin angka aplikasi.
class CloseShiftScreen extends ConsumerStatefulWidget {
  const CloseShiftScreen({super.key, required this.openShift});

  final ShiftWithUser openShift;

  @override
  ConsumerState<CloseShiftScreen> createState() => _CloseShiftScreenState();
}

class _CloseShiftScreenState extends ConsumerState<CloseShiftScreen> {
  int? _countedCash;
  bool _busy = false;

  Future<void> _close() async {
    final user = ref.read(sessionProvider);
    final counted = _countedCash;
    if (user == null || counted == null) return;
    final repository = ref.read(shiftRepositoryProvider);
    final shiftId = widget.openShift.shift.id;

    setState(() => _busy = true);
    try {
      final summary = await repository.summaryOf(shiftId);
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (_) => _ConfirmCloseDialog(summary: summary, countedCash: counted),
      );
      if (confirmed == true && mounted) {
        await repository.closeShift(
            actor: user, shiftId: shiftId, countedCash: counted);
        if (mounted) {
          Navigator.of(context).pop();
          return;
        }
      }
    } catch (e) {
      if (mounted) showMessage(context, messageOf(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final open = widget.openShift;
    return Scaffold(
      appBar: AppBar(title: const Text('Tutup shift')),
      body: CenteredBody(
        children: [
          Text('Shift ${open.user.name}',
              style: Theme.of(context).textTheme.titleLarge),
          Text('Dibuka ${formatDateTimeWib(open.shift.openedAt)}'),
          const SizedBox(height: 24),
          MoneyField(
            label: 'Uang di laci sekarang',
            helperText: 'Hitung semua uang tunai, termasuk modal awal.',
            onChanged: (value) => setState(() => _countedCash = value),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _busy || _countedCash == null ? null : _close,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            child: const Text('Lanjut'),
          ),
        ],
      ),
    );
  }
}

class _ConfirmCloseDialog extends StatelessWidget {
  const _ConfirmCloseDialog({required this.summary, required this.countedCash});

  final ShiftSummary summary;
  final int countedCash;

  @override
  Widget build(BuildContext context) {
    final difference = countedCash - summary.expectedCash;
    return AlertDialog(
      title: const Text('Tutup shift ini?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AmountRow('Transaksi', '${summary.saleCount}'),
            AmountRow('Penjualan QRIS', formatRupiah(summary.qrisSales)),
            AmountRow('Penjualan tunai', formatRupiah(summary.cashSales)),
            AmountRow('Modal awal', formatRupiah(summary.openingCash)),
            const Divider(),
            AmountRow('Kas seharusnya', formatRupiah(summary.expectedCash)),
            AmountRow('Hitungan kamu', formatRupiah(countedCash)),
            AmountRow(
              'Selisih',
              differenceLabel(difference),
              bold: true,
              color: difference == 0 ? null : Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 12),
            const Text('Shift yang sudah ditutup tidak bisa dibuka lagi.'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Hitung ulang'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Tutup shift'),
        ),
      ],
    );
  }
}
