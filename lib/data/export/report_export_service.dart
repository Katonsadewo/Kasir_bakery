import 'dart:isolate';

import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../../domain/report_period.dart';
import '../app_database.dart';
import '../repositories/report_repository.dart';
import 'export_text.dart';
import 'report_excel.dart';
import 'report_file_output.dart';
import 'report_pdf.dart';

enum ExportResult { saved, shared, cancelled }

/// Satu-satunya jalan mengunduh laporan dari layar. Khusus owner.
class ReportExportService {
  ReportExportService(this._reports, this._output, {AssetBundle? assets})
      : _assets = assets ?? rootBundle;

  final ReportRepository _reports;
  final ReportFileOutput _output;
  final AssetBundle _assets;

  /// Mengambil data, membuat berkas, lalu menyimpan atau membagikannya.
  /// Tercatat di audit_log, kecuali bila dibatalkan pengguna.
  Future<ExportResult> export({
    required User actor,
    required ReportPeriod period,
    required ExportFormat format,
    required ExportMethod method,
  }) async {
    final file =
        await buildFile(actor: actor, period: period, format: format);
    final done = switch (method) {
      ExportMethod.simpan => await _output.save(file),
      ExportMethod.bagikan => await _output.share(file),
    };
    if (!done) return ExportResult.cancelled;

    await _reports.recordExport(
        actor: actor, period: period, format: format, method: method);
    return switch (method) {
      ExportMethod.simpan => ExportResult.saved,
      ExportMethod.bagikan => ExportResult.shared,
    };
  }

  Future<ReportFile> buildFile({
    required User actor,
    required ReportPeriod period,
    required ExportFormat format,
  }) async {
    // Memeriksa owner di database.
    final report = await _reports.period(actor: actor, period: period);
    return ReportFile(
      name: reportFileName(period, format),
      mimeType: format.mimeType,
      bytes: switch (format) {
        ExportFormat.xlsx => await _excelInIsolate(report),
        ExportFormat.pdf => await _pdfInIsolate(report, await _fonts()),
      },
    );
  }

  /// Aset hanya bisa dibaca di isolate utama.
  Future<ReportFonts> _fonts() async => (
        regular: await _font('Roboto-Regular.ttf'),
        bold: await _font('Roboto-Bold.ttf'),
      );

  Future<Uint8List> _font(String name) async =>
      Uint8List.sublistView(await _assets.load('assets/fonts/$name'));
}

// Di luar kelas supaya yang dikirim ke isolate hanya datanya, tanpa database.
Future<Uint8List> _excelInIsolate(PeriodReport report) =>
    Isolate.run(() => buildReportExcel(report));

Future<Uint8List> _pdfInIsolate(PeriodReport report, ReportFonts fonts) =>
    Isolate.run(() async {
      // Isolate baru belum punya nama hari dan bulan Indonesia.
      await initializeDateFormatting('id_ID');
      return buildReportPdf(report, fonts);
    });
