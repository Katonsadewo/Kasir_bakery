import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_exception.dart';
import '../../core/format.dart';
import '../../core/time.dart';
import '../../data/providers.dart';
import 'shift_widgets.dart';

class ShiftHistoryScreen extends ConsumerWidget {
  const ShiftHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      appBar: AppBar(title: const Text('Riwayat shift')),
      body: ref.watch(shiftHistoryProvider).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text(messageOf(e))),
            data: (history) => history.isEmpty
                ? const Center(child: Text('Belum ada shift.'))
                : ListView.builder(
                    padding: const EdgeInsets.all(16),
                    itemCount: history.length,
                    itemBuilder: (context, i) {
                      final shift = history[i].shift;
                      final closedAt = shift.closedAt;
                      final difference = shift.cashDifference ?? 0;
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(history[i].user.name,
                                  style: Theme.of(context).textTheme.titleMedium),
                              Text('Buka ${formatDateTimeWib(shift.openedAt)}'),
                              Text(closedAt == null
                                  ? 'Masih terbuka'
                                  : 'Tutup ${formatDateTimeWib(closedAt)}'),
                              const SizedBox(height: 8),
                              AmountRow('Modal awal', formatRupiah(shift.openingCash)),
                              if (closedAt != null) ...[
                                AmountRow('Kas seharusnya',
                                    formatRupiah(shift.expectedCash ?? 0)),
                                AmountRow('Hitungan kasir',
                                    formatRupiah(shift.countedCash ?? 0)),
                                AmountRow(
                                  'Selisih',
                                  differenceLabel(difference),
                                  bold: true,
                                  color: difference == 0
                                      ? null
                                      : Theme.of(context).colorScheme.error,
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
    );
  }
}
