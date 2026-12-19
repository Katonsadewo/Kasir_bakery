import '../core/app_exception.dart';
import '../core/time.dart';

/// Rentang tanggal bisnis (YYYY-MM-DD, WIB), [from] dan [to] termasuk.
class ReportPeriod {
  /// Rentang bebas; melempar bila tanggalnya tidak sah atau terbalik.
  factory ReportPeriod(String from, String to) {
    if (!isBusinessDate(from) || !isBusinessDate(to)) {
      throw const AppException('Tanggal laporan tidak valid.');
    }
    // Urutan teks YYYY-MM-DD sama dengan urutan tanggal.
    if (from.compareTo(to) > 0) {
      throw const AppException(
          'Tanggal mulai tidak boleh setelah tanggal selesai.');
    }
    return ReportPeriod._(from, to);
  }

  const ReportPeriod._(this.from, this.to);

  /// Hari ini saja. [today] = tanggal bisnis hari ini.
  factory ReportPeriod.today(String today) => ReportPeriod(today, today);

  /// Hari ini dan 6 hari sebelumnya.
  factory ReportPeriod.last7Days(String today) =>
      ReportPeriod(addDays(today, -6), today);

  /// Tanggal 1 bulan ini sampai hari ini.
  factory ReportPeriod.thisMonth(String today) =>
      ReportPeriod('${today.substring(0, 8)}01', today);

  final String from;
  final String to;

  /// Semua tanggal dalam periode, dari yang paling awal.
  List<String> get dates => [
        for (var d = from; d.compareTo(to) <= 0; d = addDays(d, 1)) d,
      ];

  @override
  bool operator ==(Object other) =>
      other is ReportPeriod && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}
