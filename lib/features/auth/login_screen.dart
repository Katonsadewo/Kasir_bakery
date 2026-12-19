import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_exception.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/pin_pad.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';
import '../../data/repositories/auth_repository.dart';

/// Pilih nama, lalu ketik PIN.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  User? _selected;
  String? _error;

  void _select(User? user) => setState(() {
        _selected = user;
        _error = null;
      });

  Future<void> _login(String pin) async {
    final session = ref.read(sessionProvider.notifier);
    try {
      session.start(await ref
          .read(authRepositoryProvider)
          .login(userId: _selected!.id, pin: pin));
    } catch (e) {
      if (mounted) setState(() => _error = messageOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final selected = _selected;
    final users = (ref.watch(usersProvider).valueOrNull ?? const <User>[])
        .where((u) => u.isActive);
    final openShift = ref.watch(openShiftProvider).valueOrNull;

    return PopScope(
      canPop: selected == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(null);
      },
      child: Scaffold(
        body: CenteredBody(
          children: [
            Text('Kasir Donat',
                textAlign: TextAlign.center, style: text.headlineMedium),
            const SizedBox(height: 8),
            Text(
              selected == null ? 'Siapa yang bertugas?' : 'PIN ${selected.name}',
              textAlign: TextAlign.center,
              style: text.titleMedium,
            ),
            const SizedBox(height: 24),
            if (selected == null)
              for (final user in users)
                Card(
                  child: ListTile(
                    minTileHeight: 72,
                    leading: CircleAvatar(
                        child: Text(user.name.characters.first.toUpperCase())),
                    title: Text(user.name, style: text.titleMedium),
                    subtitle: Text([
                      user.isOwner ? 'Owner' : 'Kasir',
                      if (openShift?.user.id == user.id) 'shift terbuka',
                    ].join(' · ')),
                    onTap: () => _select(user),
                  ),
                )
            else ...[
              PinPad(
                key: ValueKey(selected.id),
                onSubmit: _login,
                errorText: _error,
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => _select(null),
                child: const Text('Ganti pengguna'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
