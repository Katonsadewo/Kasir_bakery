import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_exception.dart';
import '../../core/format.dart';
import '../../core/time.dart';
import '../../core/widgets/centered_body.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/shift_repository.dart';
import '../menu/menu_preview_screen.dart';
import '../settings/users_screen.dart';
import '../shifts/close_shift_screen.dart';
import '../shifts/open_shift_screen.dart';
import '../shifts/shift_history_screen.dart';

/// Beranda setelah login. Tombol jualan menyusul di langkah 3.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, required this.user});

  final User user;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void go(Widget screen) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen));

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
                  onOpen: () => go(const OpenShiftScreen()),
                  onClose: () => go(CloseShiftScreen(openShift: open!)),
                ),
              ),
          const SizedBox(height: 16),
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
          if (user.isOwner)
            ListTile(
              leading: const Icon(Icons.people_outline),
              title: const Text('Pengguna dan PIN'),
              onTap: () => go(const UsersScreen()),
            ),
        ],
      ),
    );
  }
}

class _ShiftCard extends StatelessWidget {
  const _ShiftCard({
    required this.user,
    required this.open,
    required this.onOpen,
    required this.onClose,
  });

  final User user;
  final ShiftWithUser? open;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final open = this.open;
    final text = Theme.of(context).textTheme;
    final canClose = open != null && (open.user.id == user.id || user.isOwner);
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
