import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_exception.dart';
import '../../core/widgets/centered_body.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../data/repositories/auth_repository.dart';
import '../auth/new_pin_screen.dart';

/// Khusus owner: tambah pengguna, ganti PIN, aktif/nonaktif.
class UsersScreen extends ConsumerWidget {
  const UsersScreen({super.key});

  Future<void> _run(
      BuildContext context, Future<void> Function() action, String success) async {
    try {
      await action();
      if (context.mounted) showMessage(context, success);
    } catch (e) {
      if (context.mounted) showMessage(context, messageOf(e));
    }
  }

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final repository = ref.read(authRepositoryProvider);
    final actor = ref.read(sessionProvider);
    if (actor == null) return;
    final input = await showDialog<({String name, String role})>(
      context: context,
      builder: (_) => const _AddUserDialog(),
    );
    if (input == null || !context.mounted) return;
    final pin = await askNewPin(context, name: input.name);
    if (pin == null || !context.mounted) return;
    await _run(
      context,
      () => repository.addUser(
          actor: actor, name: input.name, role: input.role, pin: pin),
      '${input.name} ditambahkan.',
    );
  }

  Future<void> _changePin(BuildContext context, WidgetRef ref, User user) async {
    final repository = ref.read(authRepositoryProvider);
    final actor = ref.read(sessionProvider);
    if (actor == null) return;
    final pin = await askNewPin(context, name: user.name);
    if (pin == null || !context.mounted) return;
    await _run(
      context,
      () => repository.changePin(actor: actor, userId: user.id, pin: pin),
      'PIN ${user.name} diganti.',
    );
  }

  Future<void> _setActive(
      BuildContext context, WidgetRef ref, User user, bool active) async {
    final actor = ref.read(sessionProvider);
    if (actor == null) return;
    await _run(
      context,
      () => ref
          .read(authRepositoryProvider)
          .setActive(actor: actor, userId: user.id, active: active),
      '${user.name} ${active ? 'diaktifkan' : 'dinonaktifkan'}.',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final users = ref.watch(usersProvider).valueOrNull ?? const <User>[];
    final session = ref.watch(sessionProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Pengguna')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context, ref),
        icon: const Icon(Icons.person_add),
        label: const Text('Tambah'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
        children: [
          for (final user in users)
            Card(
              child: ListTile(
                enabled: user.isActive,
                title: Text(user.name),
                subtitle: Text([
                  user.isOwner ? 'Owner' : 'Kasir',
                  if (!user.isActive) 'nonaktif',
                ].join(' · ')),
                trailing: PopupMenuButton<VoidCallback>(
                  onSelected: (action) => action(),
                  itemBuilder: (_) => [
                    if (user.isActive)
                      PopupMenuItem(
                        value: () => _changePin(context, ref, user),
                        child: const Text('Ganti PIN'),
                      ),
                    if (user.id != session?.id)
                      PopupMenuItem(
                        value: () => _setActive(context, ref, user, !user.isActive),
                        child: Text(user.isActive ? 'Nonaktifkan' : 'Aktifkan'),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AddUserDialog extends StatefulWidget {
  const _AddUserDialog();

  @override
  State<_AddUserDialog> createState() => _AddUserDialogState();
}

class _AddUserDialogState extends State<_AddUserDialog> {
  final _name = TextEditingController();
  String _role = roleCashier;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _next() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop((name: name, role: _role));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Tambah pengguna'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              autofocus: true,
              maxLength: 30,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nama'),
              onSubmitted: (_) => _next(),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: roleCashier, label: Text('Kasir')),
                ButtonSegment(value: roleOwner, label: Text('Owner')),
              ],
              selected: {_role},
              onSelectionChanged: (s) => setState(() => _role = s.first),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(onPressed: _next, child: const Text('Lanjut buat PIN')),
      ],
    );
  }
}
