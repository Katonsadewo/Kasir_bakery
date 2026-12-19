import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/text_dialog.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../data/repositories/auth_repository.dart';
import 'device_role_section.dart';
import 'users_screen.dart';

/// Peran perangkat untuk semua; pengguna dan nama toko khusus owner.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  Future<void> _editStoreName(
      BuildContext context, WidgetRef ref, User owner, String current) async {
    final settings = ref.read(settingsRepositoryProvider);
    final name = await askText(
      context,
      title: 'Nama toko di struk',
      initial: current,
      maxLength: 40,
    );
    if (name == null || !context.mounted) return;
    try {
      await settings.setStoreName(actor: owner, name: name);
      if (context.mounted) showMessage(context, 'Nama toko disimpan.');
    } catch (e) {
      if (context.mounted) showMessage(context, messageOf(e));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionProvider);
    final storeName = ref.watch(storeNameProvider).valueOrNull;
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: CenteredBody(
        maxWidth: 560,
        children: [
          const DeviceRoleSection(),
          if (user != null && user.isOwner) ...[
            const SizedBox(height: 24),
            ListTile(
              leading: const Icon(Icons.people_outline),
              title: const Text('Pengguna dan PIN'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const UsersScreen())),
            ),
            ListTile(
              leading: const Icon(Icons.storefront_outlined),
              title: const Text('Nama toko di struk'),
              subtitle: Text(storeName ?? ''),
              onTap: storeName == null
                  ? null
                  : () => _editStoreName(context, ref, user, storeName),
            ),
          ],
        ],
      ),
    );
  }
}
