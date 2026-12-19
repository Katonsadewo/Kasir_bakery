import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_exception.dart';
import '../../core/format.dart';
import '../../core/time.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/text_dialog.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/shift_repository.dart';
import '../../domain/cart.dart';
import '../cashier/cashier_screen.dart';
import '../menu/menu_preview_screen.dart';
import '../settings/users_screen.dart';
import '../shifts/close_shift_screen.dart';
import '../shifts/open_shift_screen.dart';
import '../shifts/shift_history_screen.dart';
import '../stock/stock_screen.dart';

/// Beranda setelah login: shift, tombol jualan, dan menu lain.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.user});

  final User user;

  Future<void> _editStoreName(
      BuildContext context, WidgetRef ref, String current) async {
    final settings = ref.read(settingsRepositoryProvider);
    final name = await askText(
      context,
      title: 'Nama toko di struk',
      initial: current,
      maxLength: 40,
    );
    if (name == null || !context.mounted) return;
    try {
      await settings.setStoreName(actor: user, name: name);
      if (context.mounted) showMessage(context, 'Nama toko disimpan.');
    } catch (e) {
      if (context.mounted) showMessage(context, messageOf(e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void go(Widget screen) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));

    final cart = ref.watch(cartProvider).valueOrNull;
    final storeName = ref.watch(storeNameProvider).valueOrNull;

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
          ref.watch(openShiftProvider).when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Text(messageOf(e)),
                data: (open) => _ShiftCard(
                  user: user,
                  open: open,
                  onSell: () => go(const CashierScreen()),
                  onOpen: () => go(const OpenShiftScreen()),
                  onClose: () => go(CloseShiftScreen(openShift: open!)),
                ),
              ),
          if (cart != null && !cart.isEmpty) _UnpaidOrderCard(cart: cart),
          const SizedBox(height: 16),
          ListTile(
            leading: const Icon(Icons.inventory_2_outlined),
            title: const Text('Stok hari ini'),
            onTap: () => go(const StockScreen()),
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
          if (user.isOwner) ...[
            ListTile(
              leading: const Icon(Icons.people_outline),
              title: const Text('Pengguna dan PIN'),
              onTap: () => go(const UsersScreen()),
            ),
            ListTile(
              leading: const Icon(Icons.storefront_outlined),
              title: const Text('Nama toko di struk'),
              subtitle: Text(storeName ?? ''),
              onTap: storeName == null
                  ? null
                  : () => _editStoreName(context, ref, storeName),
            ),
          ],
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
