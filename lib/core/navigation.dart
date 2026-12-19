import 'package:material_ui/material_ui.dart';

/// Menutup layar ini setelah menunggu sesuatu. Tidak melakukan apa pun bila
/// layarnya sudah ditutup, misal oleh kunci otomatis; tanpa ini yang tertutup
/// malah layar login.
void popIfCurrent<T>(BuildContext context, [T? result]) {
  if (context.mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
    Navigator.of(context).pop(result);
  }
}
