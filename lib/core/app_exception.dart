/// Kesalahan yang pesannya boleh langsung ditampilkan ke pengguna.
class AppException implements Exception {
  const AppException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Pesan ramah untuk kesalahan apa pun.
String messageOf(Object error) =>
    error is AppException ? error.message : 'Terjadi kesalahan: $error';
