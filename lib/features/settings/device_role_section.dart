import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/widgets/confirm_dialog.dart';
import '../../core/widgets/info_card.dart';
import '../../core/widgets/load_error.dart';
import '../../data/providers.dart';
import '../../data/repositories/device_repository.dart';
import '../auth/owner_approval_screen.dart';

String deviceRoleLabel(DeviceRole role) => switch (role) {
      DeviceRole.cashier => 'Perangkat kasir',
      DeviceRole.stock => 'Perangkat stok',
    };

/// Peran perangkat ini dan tombol menggantinya dengan PIN owner.
class DeviceRoleSection extends ConsumerWidget {
  const DeviceRoleSection({super.key});

  Future<void> _change(
      BuildContext context, WidgetRef ref, DeviceRole role) async {
    final toCashier = role == DeviceRole.cashier;
    final label = deviceRoleLabel(role).toLowerCase();
    final confirmed = await askConfirm(
      context,
      title: 'Jadikan $label?',
      message: toCashier
          ? 'Pastikan perangkat lain yang tadinya menjadi kasir sudah '
              'dijadikan perangkat stok. Hanya satu perangkat yang boleh '
              'menjadi kasir.'
          : 'Perangkat ini tidak bisa dipakai membuka shift, jualan, atau '
              'membatalkan transaksi sampai dijadikan perangkat kasir lagi.',
      action: 'Lanjut',
    );
    if (!confirmed || !context.mounted) return;
    final actor = ref.read(sessionProvider);
    if (actor == null) return;
    final device = ref.read(deviceRepositoryProvider);
    await askOwnerApproval(
      context,
      request: 'Menjadikan perangkat ini $label.',
      onApprove: (owner, pin) => device.changeRole(
          actor: actor, ownerId: owner.id, pin: pin, role: role),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Peran perangkat', style: text.titleLarge),
        const SizedBox(height: 8),
        ref.watch(deviceRoleProvider).when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => LoadError(
                  error: e, onRetry: () => ref.invalidate(deviceRoleProvider)),
              data: (role) => _RoleCard(
                role: role,
                blockedReason: _blockedReason(ref),
                onChange: (next) => _change(context, ref, next),
              ),
            ),
        const SizedBox(height: 8),
        const InfoCard(
          'Fitur sinkron belum tersedia, jadi setiap perangkat menyimpan '
          'datanya sendiri. Stok dan penjualan di perangkat lain tidak '
          'terlihat di sini.\n\n'
          'Hanya satu perangkat yang boleh menjadi kasir.',
          title: 'Data antar perangkat belum tersambung',
        ),
      ],
    );
  }

  /// Kenapa peran belum bisa diganti; null bila bisa. Lapisan data memeriksa
  /// lagi, ini supaya owner tidak mengetik PIN percuma.
  String? _blockedReason(WidgetRef ref) {
    final shift = ref.watch(openShiftProvider);
    final cart = ref.watch(cartProvider).valueOrNull;
    if (!shift.hasValue || cart == null) return 'Memeriksa shift dan pesanan.';
    final open = shift.value;
    if (open != null) {
      return 'Shift ${open.user.name} masih terbuka. Tutup dulu sebelum '
          'mengganti peran.';
    }
    if (!cart.isEmpty) {
      return 'Masih ada pesanan belum dibayar. Selesaikan atau kosongkan dulu.';
    }
    return null;
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.role,
    required this.blockedReason,
    required this.onChange,
  });

  final DeviceRole role;
  final String? blockedReason;
  final ValueChanged<DeviceRole> onChange;

  @override
  Widget build(BuildContext context) {
    final isCashier = role == DeviceRole.cashier;
    final next = isCashier ? DeviceRole.stock : DeviceRole.cashier;
    final blockedReason = this.blockedReason;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Sekarang: ${deviceRoleLabel(role)}',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(isCashier
                ? 'Dipakai membuka shift, jualan, dan mencatat stok.'
                : 'Hanya untuk mencatat stok dan melihat data di perangkat '
                    'ini. Tidak bisa jualan.'),
            const SizedBox(height: 16),
            if (blockedReason != null) ...[
              Text(blockedReason),
              const SizedBox(height: 8),
            ],
            FilledButton.tonal(
              onPressed: blockedReason == null ? () => onChange(next) : null,
              style:
                  FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
              child: Text('Jadikan ${deviceRoleLabel(next).toLowerCase()}',
                  textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}
