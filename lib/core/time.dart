/// WIB = UTC+7, tanpa DST.
const _wib = Duration(hours: 7);

int nowMs() => DateTime.now().toUtc().millisecondsSinceEpoch;

/// Tanggal bisnis (YYYY-MM-DD, WIB) dari epoch milidetik UTC.
String businessDateOf(int epochMs) {
  final d = DateTime.fromMillisecondsSinceEpoch(epochMs, isUtc: true).add(_wib);
  final m = d.month.toString().padLeft(2, '0');
  final day = d.day.toString().padLeft(2, '0');
  return '${d.year}-$m-$day';
}
