import 'package:material_ui/material_ui.dart';

/// Apakah layar ini masih terbuka dan paling atas. Periksa setelah menunggu
/// sesuatu: kunci otomatis bisa sudah menutup layarnya selama itu.
bool isCurrentScreen(BuildContext context) =>
    context.mounted && (ModalRoute.of(context)?.isCurrent ?? false);

/// Menutup layar ini setelah menunggu sesuatu. Tidak melakukan apa pun bila
/// layarnya sudah ditutup, misal oleh kunci otomatis; tanpa ini yang tertutup
/// malah layar login.
void popIfCurrent<T>(BuildContext context, [T? result]) {
  if (isCurrentScreen(context)) Navigator.of(context).pop(result);
}

/// Mengganti layar ini dengan [screen], dengan pemeriksaan yang sama seperti
/// [popIfCurrent].
void replaceIfCurrent(BuildContext context, Widget screen) {
  if (isCurrentScreen(context)) {
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute<void>(builder: (_) => screen));
  }
}
