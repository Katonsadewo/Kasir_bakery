import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/navigation.dart';
import '../../core/widgets/bottom_action.dart';
import '../../core/widgets/centered_body.dart';
import '../../data/app_database.dart';
import '../../data/providers.dart';

/// Kerangka form menu: isian, galat, dan tombol simpan di atas keyboard.
class MenuForm extends ConsumerStatefulWidget {
  const MenuForm({
    super.key,
    required this.title,
    required this.missing,
    required this.onSave,
    required this.children,
  });

  final String title;

  /// Yang masih harus diisi; tombol simpan mati selama tidak null.
  final String? missing;

  /// Menyimpan lalu menutup atau mengganti layar. Bila melempar, pesannya
  /// tampil dan isian tetap utuh.
  final Future<void> Function(MenuRepository menu, User actor) onSave;
  final List<Widget> children;

  @override
  ConsumerState<MenuForm> createState() => _MenuFormState();
}

class _MenuFormState extends ConsumerState<MenuForm> {
  bool _busy = false;
  String? _error;

  Future<void> _save() async {
    final actor = ref.read(sessionProvider);
    if (_busy || actor == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onSave(ref.read(menuRepositoryProvider), actor);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = messageOf(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(widget.title)),
        // Isian tidak bisa diubah selagi disimpan.
        body: AbsorbPointer(
          absorbing: _busy,
          child: CenteredBody(children: widget.children),
        ),
        bottomNavigationBar: BottomAction(
          label: 'Simpan',
          note: widget.missing ?? _error,
          noteIsError: widget.missing == null,
          onPressed: _busy || widget.missing != null ? null : _save,
        ),
      ),
    );
  }
}

/// Menutup form yang sudah tersimpan. Tidak melakukan apa pun bila layarnya
/// sudah ditutup kunci otomatis.
void closeMenuForm(BuildContext context, String message) {
  if (!isCurrentScreen(context)) return;
  showMessage(context, message);
  Navigator.of(context).pop();
}

/// [MenuForm.missing] untuk isian harga.
String? missingPrice(int? price) => price == null
    ? 'Isi harganya dulu.'
    : price == 0
        ? 'Harga harus lebih dari 0.'
        : null;

/// Isian nama kategori, sub kategori, atau rasa.
class MenuNameField extends StatelessWidget {
  const MenuNameField({
    super.key,
    required this.controller,
    required this.label,
    required this.onChanged,
    this.helperText,
    this.autofocus = true,
  });

  final TextEditingController controller;
  final String label;
  final String? helperText;
  final bool autofocus;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        autofocus: autofocus,
        maxLength: maxNameLength,
        textCapitalization: TextCapitalization.sentences,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: label,
          helperText: helperText,
          helperMaxLines: 5,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => onChanged(),
      );
}
