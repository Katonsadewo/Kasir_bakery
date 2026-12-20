import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/navigation.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/confirm_dialog.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';

/// Daftar yang bisa digulir di satu tab layar Menu dan harga.
class MenuList extends StatelessWidget {
  const MenuList({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      );
}

/// Hal yang perlu diperhatikan, misal "Berhenti dijual". Selalu ikon dan
/// tulisan, bukan hanya warna.
class MenuWarning extends StatelessWidget {
  const MenuWarning(this.message, {super.key, this.icon = Icons.block});

  final String message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.error;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(message, style: TextStyle(color: color))),
      ],
    );
  }
}

/// Tombol aksi owner. [target] hanya dibacakan pembaca layar, karena tulisan
/// tombol yang sama berulang di layar.
class MenuAction extends StatelessWidget {
  const MenuAction(this.label,
      {super.key,
      required this.target,
      required this.icon,
      required this.onPressed});

  final String label;
  final String target;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: onPressed,
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        icon: Icon(icon),
        label: Text(label, semanticsLabel: '$label $target'),
      );
}

/// Aksi owner yang jarang dipakai, di balik titik tiga. Aksi null tampil mati.
class MenuMoreButton extends StatelessWidget {
  const MenuMoreButton(
      {super.key, required this.target, required this.actions});

  /// Dibacakan pembaca layar, misal "kategori Donat".
  final String target;
  final Map<String, VoidCallback?> actions;

  @override
  Widget build(BuildContext context) => PopupMenuButton<VoidCallback>(
        tooltip: 'Atur $target',
        onSelected: (action) => action(),
        itemBuilder: (_) => [
          for (final MapEntry(key: label, value: action) in actions.entries)
            PopupMenuItem(
                value: action, enabled: action != null, child: Text(label)),
        ],
      );
}

/// Nama paket yang terpengaruh, atau jumlahnya saja bila banyak.
String bundleNames(List<String> names) =>
    names.length > 3 ? '${names.length} paket' : names.join(', ');

void openMenuForm(BuildContext context, Widget form) => Navigator.of(context)
    .push(MaterialPageRoute<void>(builder: (_) => form));

/// Mengubah status [name] lewat [setActive]. Berhenti jual ditanya dulu dengan
/// menyebut [effect]; jual lagi langsung.
Future<void> changeSelling(
  BuildContext context,
  WidgetRef ref, {
  required String name,
  required bool active,
  required String effect,
  required Future<void> Function(MenuRepository menu, User actor) setActive,
}) async {
  if (!active) {
    final confirmed = await askConfirm(
      context,
      title: 'Berhenti jual $name?',
      message: '$effect\n\nRiwayat dan laporan tidak berubah, dan bisa dijual '
          'lagi kapan saja.',
      action: 'Berhenti jual',
    );
    if (!confirmed || !context.mounted) return;
  }
  final actor = ref.read(sessionProvider);
  if (actor == null) return;
  String message;
  try {
    await setActive(ref.read(menuRepositoryProvider), actor);
    message = active ? '$name dijual lagi.' : '$name berhenti dijual.';
  } catch (e) {
    message = messageOf(e);
  }
  if (context.mounted && isCurrentScreen(context)) {
    showMessage(context, message);
  }
}
