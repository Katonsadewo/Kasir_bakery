import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/load_error.dart';
import '../../data/providers.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/device_repository.dart';
import 'sale_tile.dart';

/// Transaksi hari ini. Owner melihat semua, kasir hanya shift miliknya.
class SalesHistoryScreen extends ConsumerWidget {
  const SalesHistoryScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isOwner = ref.watch(sessionProvider)?.isOwner ?? false;
    final today = ref.watch(businessDateProvider);
    final isStockDevice =
        ref.watch(deviceRoleProvider).valueOrNull == DeviceRole.stock;
    return Scaffold(
      appBar: AppBar(title: const Text('Riwayat hari ini')),
      body: ref.watch(todaySalesProvider).when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => LoadError(
                error: e, onRetry: () => ref.invalidate(todaySalesProvider)),
            data: (sales) => sales.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        isStockDevice
                            ? 'Belum ada transaksi di perangkat ini. Transaksi '
                                'di perangkat kasir tidak terlihat di sini.'
                            : isOwner
                                ? 'Belum ada transaksi hari ini.'
                                : 'Belum ada transaksi di shift kamu hari ini.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: sales.length,
                        itemBuilder: (_, i) => SaleTile(
                          summary: sales[i],
                          businessDate: today,
                          showCashier: isOwner,
                        ),
                      ),
                    ),
                  ),
          ),
    );
  }
}
