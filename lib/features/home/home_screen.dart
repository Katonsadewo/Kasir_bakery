import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../core/time.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/info_card.dart';
import '../../core/widgets/load_error.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/device_repository.dart';
import '../../data/repositories/shift_repository.dart';
import '../../domain/cart.dart';
import '../cashier/cashier_screen.dart';
import '../menu/menu_preview_screen.dart';
import '../reports/daily_report_screen.dart';
import '../sales/sales_history_screen.dart';
import '../settings/settings_screen.dart';
import '../shifts/close_shift_screen.dart';
import '../shifts/open_shift_screen.dart';
import '../shifts/shift_history_screen.dart';
import '../stock/stock_screen.dart';

/// Beranda setelah login: shift, tombol jualan, dan menu lain.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.user});

  final User user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void go(Widget screen) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));

    final cart = ref.watch(cartProvider).valueOrNull;

    return Scaffold(
      appBar: AppBar(
        title: Text('${user.name} (${user.isOwner ? 'Owner' : 'Kasir'})'),
        actions: [
          TextButton.icon(
            onPressed: () => ref.read(sessionProvider.notifier).lock(),
            icon: const Icon(Icons.lock_outline),
            label: const Text('Kunci'),
          ),
        ],
      ),
      body: CenteredBody(
        maxWidth: 560,
        children: [
          // Tombol jualan baru tampil setelah peran perangkat diketahui.
          ref.watch(deviceRoleProvider).when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => LoadError(
                    error: e,
                    onRetry: () => ref.invalidate(deviceRoleProvider)),
                data: (role) => switch (role) {
                  DeviceRole.cashier => _ShiftSection(user: user),
                  DeviceRole.stock => const InfoCard(
                      'Dipakai untuk mencatat stok dan melihat data di '
                      'perangkat ini. Buka shift dan jualan dilakukan di '
                      'perangkat kasir. Perannya bisa diganti di Pengaturan.',
                      title: 'Perangkat stok',
                    ),
                },
              ),
          if (cart != null && !cart.isEmpty) _UnpaidOrderCard(cart: cart),
          const SizedBox(height: 16),
          ListTile(
            leading: const Icon(Icons.inventory_2_outlined),
            title: const Text('Stok hari ini'),
            onTap: () => go(const StockScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.receipt_long_outlined),
            title: const Text('Riwayat hari ini'),
            onTap: () => go(const SalesHistoryScreen()),
          ),
          if (user.isOwner)
            ListTile(
              leading: const Icon(Icons.bar_chart),
              title: const Text('Laporan harian'),
              onTap: () => go(const DailyReportScreen()),
            ),
          ListTile(
            leading: const Icon(Icons.restaurant_menu),
            title: const Text('Menu dan harga'),
            onTap: () => go(const MenuPreviewScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('Riwayat shift'),
            onTap: () => go(const ShiftHistoryScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined),
            title: const Text('Pengaturan'),
            onTap: () => go(const SettingsScreen()),
          ),
        ],
      ),
    );
  }
}

/// Penanda draf pesanan, supaya tidak terlupa setelah pindah layar.
class _UnpaidOrderCard extends StatelessWidget {
  const _UnpaidOrderCard({required this.cart});

  final Cart cart;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      color: colors.tertiaryContainer,
      child: ListTile(
        textColor: colors.onTertiaryContainer,
        iconColor: colors.onTertiaryContainer,
        leading: const Icon(Icons.shopping_basket_outlined),
        title: const Text('Ada pesanan belum dibayar'),
        subtitle: Text('${cart.pieces} pcs · ${formatRupiah(cart.total)}'),
      ),
    );
  }
}

class _ShiftSection extends ConsumerWidget {
  const _ShiftSection({required this.user});

  final User user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void go(Widget screen) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));

    return ref.watch(openShiftProvider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => LoadError(
              error: e, onRetry: () => ref.invalidate(openShiftProvider)),
          data: (open) => _ShiftCard(
            user: user,
            open: open,
            onSell: () => go(const CashierScreen()),
            onOpen: () => go(const OpenShiftScreen()),
            onClose: () => go(CloseShiftScreen(openShift: open!)),
          ),
        );
  }
}

class _ShiftCard extends StatelessWidget {
  const _ShiftCard({
    required this.user,
    required this.open,
    required this.onSell,
    required this.onOpen,
    required this.onClose,
  });

  final User user;
  final ShiftWithUser? open;
  final VoidCallback onSell;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final open = this.open;
    final text = Theme.of(context).textTheme;
    final canSell = open != null && open.user.id == user.id;
    final canClose = open != null && (canSell || user.isOwner);
    final buttonStyle =
        FilledButton.styleFrom(minimumSize: const Size.fromHeight(56));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(open == null ? 'Belum ada shift' : 'Shift ${open.user.name} terbuka',
                style: text.titleLarge),
            const SizedBox(height: 4),
            Text(open == null
                ? 'Buka shift dulu sebelum mulai jualan.'
                : 'Sejak ${formatDateTimeWib(open.shift.openedAt)} · '
                    'modal ${formatRupiah(open.shift.openingCash)}'),
            const SizedBox(height: 16),
            if (canSell) ...[
              FilledButton.icon(
                onPressed: onSell,
                style: buttonStyle,
                icon: const Icon(Icons.point_of_sale),
                label: const Text('Mulai jualan'),
              ),
              const SizedBox(height: 12),
            ],
            if (open == null)
              FilledButton(
                  onPressed: onOpen,
                  style: buttonStyle,
                  child: const Text('Buka shift'))
            else if (canClose)
              FilledButton.tonal(
                  onPressed: onClose,
                  style: buttonStyle,
                  child: const Text('Tutup shift'))
            else
              Text('Minta ${open.user.name} atau owner menutup shift ini dulu.'),
          ],
        ),
      ),
    );
  }
}
