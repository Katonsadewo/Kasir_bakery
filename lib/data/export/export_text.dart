import '../../domain/report_period.dart';
import '../repositories/report_repository.dart';

/// Teks pengguna yang aman untuk XML dan PDF: karakter kontrol dibuang (tab
/// dan baris baru tetap), panjangnya dibatasi sebesar batas sel Excel.
String cleanText(String text) {
  final clean = text
      .replaceAll(RegExp(r'\r\n?'), '\n')
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F\x7F\uFFFE\uFFFF]'), '');
  return clean.length <= _maxCellText ? clean : clean.substring(0, _maxCellText);
}

const _maxCellText = 32767;

/// Keterangan di Ringkasan, sama di Excel dan PDF.
List<String> reportNotes(PeriodReport report) => [
      'Hanya berisi data dari perangkat ini.',
      'Transaksi yang dibatalkan tidak masuk total.',
      if (report.hasOpenShift)
        'Masih ada shift terbuka, jadi angkanya belum final.',
      if (report.hasOldStockDays)
        'Sebelum stok terbawa, stok mulai dari 0 tiap hari, jadi sisa kemarin '
            'dan sisa akhirnya kosong.',
    ];

/// Misal laporan_2026-12-01_2026-12-19.xlsx.
String reportFileName(ReportPeriod period, ExportFormat format) =>
    'laporan_${period.from}_${period.to}.${format.name}';
