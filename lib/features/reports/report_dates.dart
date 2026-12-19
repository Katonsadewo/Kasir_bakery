import 'package:intl/intl.dart';

import '../../domain/report_period.dart';

/// Tanggal paling awal yang bisa dipilih di layar laporan.
const firstReportDate = '2026-01-01';

/// "13 Des 2026 sampai 19 Des 2026", atau satu tanggal bila harinya sama.
String formatPeriod(ReportPeriod period) => period.from == period.to
    ? _format(period.from)
    : '${_format(period.from)} sampai ${_format(period.to)}';

String _format(String date) =>
    DateFormat('d MMM yyyy', 'id_ID').format(DateTime.parse(date));
