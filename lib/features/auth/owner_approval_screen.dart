import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/navigation.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/pin_pad.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';

/// Meminta persetujuan owner dengan PIN, tanpa mengganti pengguna yang login.
/// [request] menjelaskan apa yang disetujui. [onApprove] memeriksa PIN
/// sekaligus mengerjakannya; bila melempar, pesannya tampil dan PIN bisa
/// dicoba lagi. Benar hanya bila [onApprove] berhasil.
Future<bool> askOwnerApproval(
  BuildContext context, {
  required String request,
  required Future<void> Function(User owner, String pin) onApprove,
}) async {
  final approved = await Navigator.of(context).push<bool>(MaterialPageRoute(
    builder: (_) => OwnerApprovalScreen(request: request, onApprove: onApprove),
  ));
  return approved ?? false;
}

class OwnerApprovalScreen extends ConsumerStatefulWidget {
  const OwnerApprovalScreen({
    super.key,
    required this.request,
    required this.onApprove,
  });

  final String request;
  final Future<void> Function(User owner, String pin) onApprove;

  @override
  ConsumerState<OwnerApprovalScreen> createState() =>
      _OwnerApprovalScreenState();
}

class _OwnerApprovalScreenState extends ConsumerState<OwnerApprovalScreen> {
  User? _selected;
  String? _error;
  bool _busy = false;

  void _select(User? owner) => setState(() {
        _selected = owner;
        _error = null;
      });

  Future<void> _submit(User owner, String pin) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onApprove(owner, pin);
      if (mounted) popIfCurrent(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = messageOf(e));
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final owners = ref.watch(activeOwnersProvider);
    final owner = owners.length == 1 ? owners.single : _selected;
    return PopScope(
      // Hasilnya harus diketahui dulu sebelum layar ditutup.
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: const Text('Persetujuan owner')),
        body: CenteredBody(
          children: [
            Text(widget.request, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (owner == null)
              ..._ownerChoices(owners)
            else ...[
              Text(
                'PIN owner: ${owner.name}',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(
                'Harus diketik sendiri oleh ${owner.name}.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              PinPad(
                key: ValueKey(owner.id),
                onSubmit: (pin) => _submit(owner, pin),
                errorText: _error,
              ),
              if (owners.length > 1)
                TextButton(
                  onPressed: _busy ? null : () => _select(null),
                  style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
                  child: const Text('Pilih owner lain'),
                ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _ownerChoices(List<User> owners) => [
        Text(
          owners.isEmpty
              ? 'Tidak ada owner aktif.'
              : 'Owner mana yang menyetujui?',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        for (final owner in owners)
          Card(
            child: ListTile(
              minTileHeight: 64,
              title: Text(owner.name),
              onTap: () => _select(owner),
            ),
          ),
      ];
}
