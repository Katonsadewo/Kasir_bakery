import 'package:intl/intl.dart';

/// WIB = UTC+7, tanpa DST.
const _wib = Duration(hours: 7);

int nowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

/// Jam dan tanggal WIB dari epoch milidetik UTC (bertanda UTC, jangan diubah
/// zona waktunya lagi).
DateTime toWib(int epochMs) =>
    DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true).add(_wib);

/// Tanggal bisnis (YYYY-MM-DD, WIB) dari epoch milidetik UTC.
String businessDateOf(int epochMs) => businessDateFrom(toWib(epochMs));

/// Tanggal kalender [d] sebagai YYYY-MM-DD, tanpa mengubah zona waktu.
String businessDateFrom(DateTime d) {
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}

/// Sisa waktu sampai tanggal bisnis berganti (tengah malam WIB).
Duration untilNextBusinessDate(int epochMs) {
  const day = Duration.millisecondsPerDay;
  return Duration(
      milliseconds: day - (epochMs + _wib.inMilliseconds) % day);
}

/// Contoh: "19 Des 2026, 08.00" (WIB).
String formatDateTimeWib(int epochMs) =>
    DateFormat('d MMM yyyy, HH.mm', 'id_ID').format(toWib(epochMs));

/// Contoh: "08.00" (WIB).
String formatTimeWib(int epochMs) =>
    DateFormat('HH.mm', 'id_ID').format(toWib(epochMs));

/// "2026-12-19" -> "Sabtu, 19 Des 2026".
String formatBusinessDate(String date) =>
    DateFormat('EEEE, d MMM yyyy', 'id_ID').format(_calendarDate(date));

/// Tanggal bisnis [days] hari setelah (atau sebelum bila minus) [date].
String addDays(String date, int days) =>
    businessDateFrom(_calendarDate(date).add(Duration(days: days)));

/// Awal tanggal bisnis [date] (00.00 WIB) sebagai epoch milidetik UTC.
int startOfBusinessDate(String date) =>
    _calendarDate(date).subtract(_wib).millisecondsSinceEpoch;

/// Apakah [date] tanggal kalender sungguhan berformat YYYY-MM-DD.
bool isBusinessDate(String date) =>
    RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) &&
    // "2026-02-31" dibaca Dart sebagai 3 Maret.
    businessDateFrom(_calendarDate(date)) == date;

/// Dalam UTC supaya hitungan hari tidak terpengaruh zona waktu perangkat.
DateTime _calendarDate(String date) => DateTime.parse('${date}T00:00:00Z');
