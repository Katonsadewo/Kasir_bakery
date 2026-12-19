import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_file_dialog/flutter_file_dialog.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/app_exception.dart';

/// Berkas laporan yang sudah jadi, belum keluar dari aplikasi.
class ReportFile {
  const ReportFile(
      {required this.name, required this.mimeType, required this.bytes});

  final String name;
  final String mimeType;
  final Uint8List bytes;
}

/// Mengeluarkan berkas dari aplikasi; diganti di tes.
abstract interface class ReportFileOutput {
  /// False bila pengguna membatalkan.
  Future<bool> save(ReportFile file);

  /// False bila pengguna membatalkan.
  Future<bool> share(ReportFile file);
}

class DeviceReportFileOutput implements ReportFileOutput {
  const DeviceReportFileOutput();

  /// Lewat pemilih lokasi Android, jadi tidak butuh izin penyimpanan.
  @override
  Future<bool> save(ReportFile file) async {
    try {
      final path = await FlutterFileDialog.saveFile(
        params: SaveFileDialogParams(
          data: file.bytes,
          fileName: file.name,
          mimeTypesFilter: [file.mimeType],
        ),
      );
      return path != null;
    } on PlatformException catch (e) {
      throw AppException(switch (e.code) {
        'activity_not_found' =>
          'Perangkat ini tidak punya aplikasi untuk memilih lokasi simpan. '
              'Coba Bagikan.',
        'already_active' => 'Pemilih lokasi masih terbuka.',
        _ => 'Berkas gagal disimpan. Periksa sisa penyimpanan lalu coba lagi.',
      });
    }
  }

  @override
  Future<bool> share(ReportFile file) async {
    final folder = Directory(
        p.join((await getTemporaryDirectory()).path, 'laporan_dibagikan'));
    // Berkas sebelumnya pasti sudah tidak dipakai; share_plus menyalinnya.
    if (await folder.exists()) await folder.delete(recursive: true);
    await folder.create(recursive: true);
    final path = p.join(folder.path, file.name);
    await File(path).writeAsBytes(file.bytes, flush: true);

    final result = await SharePlus.instance.share(ShareParams(
      files: [XFile(path, mimeType: file.mimeType)],
      subject: p.basenameWithoutExtension(file.name),
    ));
    // Status "unavailable" = hasilnya tidak diketahui; anggap dibagikan supaya
    // tetap tercatat.
    return result.status != ShareResultStatus.dismissed;
  }
}
