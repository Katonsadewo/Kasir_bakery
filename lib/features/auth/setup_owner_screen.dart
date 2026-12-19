import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/app_exception.dart';
import '../../core/widgets/centered_body.dart';
import '../../data/providers.dart';
import 'new_pin_screen.dart';

/// Muncul sekali saat aplikasi baru dipasang.
class SetupOwnerScreen extends ConsumerStatefulWidget {
  const SetupOwnerScreen({super.key});

  @override
  ConsumerState<SetupOwnerScreen> createState() => _SetupOwnerScreenState();
}

class _SetupOwnerScreenState extends ConsumerState<SetupOwnerScreen> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _next() async {
    final name = _name.text.trim();
    if (name.isEmpty) return showMessage(context, 'Nama wajib diisi.');
    final pin = await askNewPin(context, name: name);
    if (pin == null || !mounted) return;
    final session = ref.read(sessionProvider.notifier);
    try {
      session.start(await ref
          .read(authRepositoryProvider)
          .createFirstOwner(name: name, pin: pin));
    } catch (e) {
      if (mounted) showMessage(context, messageOf(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: CenteredBody(
        children: [
          Text('Selamat datang', style: text.headlineMedium),
          const SizedBox(height: 8),
          const Text(
            'Buat akun owner dulu. Kasir bisa ditambahkan setelahnya. '
            'Catat PIN owner di tempat aman, karena belum ada cara memulihkannya.',
          ),
          const SizedBox(height: 24),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            maxLength: 30,
            decoration: const InputDecoration(
              labelText: 'Nama owner',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _next(),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _next,
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            child: const Text('Lanjut buat PIN'),
          ),
        ],
      ),
    );
  }
}
