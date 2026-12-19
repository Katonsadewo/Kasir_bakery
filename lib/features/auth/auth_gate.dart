import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_exception.dart';
import '../../data/providers.dart';
import '../home/home_screen.dart';
import 'login_screen.dart';
import 'setup_owner_screen.dart';

/// Menentukan layar pertama: buat owner, login, atau beranda.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Saat terkunci, tutup semua layar dan dialog di atas layar login.
    ref.listen(sessionProvider, (_, user) {
      if (user == null) Navigator.of(context).popUntil((route) => route.isFirst);
    });

    final session = ref.watch(sessionProvider);
    return ref.watch(usersProvider).when(
          loading: () =>
              const Scaffold(body: Center(child: CircularProgressIndicator())),
          error: (e, _) => Scaffold(body: Center(child: Text(messageOf(e)))),
          data: (users) {
            if (users.isEmpty) return const SetupOwnerScreen();
            if (session == null) return const LoginScreen();
            return HomeScreen(user: session);
          },
        );
  }
}
