import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/app_exception.dart';
import '../../core/navigation.dart';
import '../../core/time.dart';
import '../../core/widgets/centered_body.dart';
import '../../core/widgets/info_card.dart';
import '../../data/export/report_export_service.dart';
import '../../data/providers.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/report_repository.dart';
import '../../domain/report_period.dart';
import 'report_dates.dart';

enum _PeriodChoice {
  today('Hari ini'),
  last7Days('7 hari terakhir'),
  thisMonth('Bulan ini'),
  custom('Pilih tanggal');

  const _PeriodChoice(this.label);
  final String label;
}

/// Menyimpan atau membagikan laporan satu periode, khusus owner.
class DownloadReportScreen extends ConsumerStatefulWidget {
  const DownloadReportScreen({super.key});

  @override
  ConsumerState<DownloadReportScreen> createState() =>
      _DownloadReportScreenState();
}

class _DownloadReportScreenState extends ConsumerState<DownloadReportScreen> {
  _PeriodChoice _choice = _PeriodChoice.today;

  /// Terisi begitu rentang dipilih; hanya dipakai untuk pilihan custom.
  ReportPeriod? _customPeriod;
  ExportFormat _format = ExportFormat.xlsx;
  bool _busy = false;

  /// Dihitung dari [today] setiap kali, supaya benar lewat tengah malam.
  ReportPeriod _period(String today) => switch (_choice) {
        _PeriodChoice.today => ReportPeriod.today(today),
        _PeriodChoice.last7Days => ReportPeriod.last7Days(today),
        _PeriodChoice.thisMonth => ReportPeriod.thisMonth(today),
        _PeriodChoice.custom => _customPeriod ?? ReportPeriod.today(today),
      };

  Future<void> _choose(_PeriodChoice choice) async {
    if (choice != _PeriodChoice.custom) {
      setState(() => _choice = choice);
      return;
    }
    final today = ref.read(businessDateProvider);
    final current = _period(today);
    final first = DateTime.parse(firstReportDate);
    final from = DateTime.parse(current.from);
    final picked = await showDateRangePicker(
      context: context,
      // 7 hari terakhir di awal Januari 2026 mulai sebelum batas pemilih.
      initialDateRange: DateTimeRange(
          start: from.isBefore(first) ? first : from,
          end: DateTime.parse(current.to)),
      firstDate: first,
      lastDate: DateTime.parse(today),
      currentDate: DateTime.parse(today),
      // Bawaannya "Simpan", bisa dikira menyimpan laporan.
      saveText: 'Pilih',
    );
    if (picked == null || !mounted) return;
    setState(() {
      _choice = _PeriodChoice.custom;
      _customPeriod = ReportPeriod(
          businessDateFrom(picked.start), businessDateFrom(picked.end));
    });
  }

  Future<void> _export(ExportMethod method) async {
    final user = ref.read(sessionProvider);
    // Ketukan kedua sebelum layar digambar ulang diabaikan.
    if (_busy || user == null) return;
    setState(() => _busy = true);
    String? message;
    try {
      final result = await ref.read(reportExportServiceProvider).export(
            actor: user,
            period: _period(ref.read(businessDateProvider)),
            format: _format,
            method: method,
          );
      message = switch (result) {
        ExportResult.saved => 'Laporan disimpan.',
        ExportResult.shared => 'Laporan dibagikan.',
        ExportResult.cancelled => null,
      };
    } catch (e) {
      message = messageOf(e);
    }
    // Selama memilih lokasi simpan, aplikasi bisa terkunci.
    if (!mounted) return;
    setState(() => _busy = false);
    if (message != null && isCurrentScreen(context)) {
      showMessage(context, message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOwner = ref.watch(sessionProvider)?.isOwner ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Unduh laporan')),
      body: isOwner
          ? _form(_period(ref.watch(businessDateProvider)))
          : const Center(child: Text('Laporan hanya untuk owner.')),
    );
  }

  Widget _form(ReportPeriod period) {
    final text = Theme.of(context).textTheme;
    final buttonStyle =
        FilledButton.styleFrom(minimumSize: const Size.fromHeight(56));
    return CenteredBody(
      maxWidth: 560,
      children: [
        Text('Periode', style: text.titleLarge),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final choice in _PeriodChoice.values)
              ChoiceChip(
                label: Text(choice.label),
                selected: _choice == choice,
                materialTapTargetSize: MaterialTapTargetSize.padded,
                onSelected: _busy ? null : (_) => _choose(choice),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(formatPeriod(period), style: text.titleMedium),
        const SizedBox(height: 24),
        Text('Format', style: text.titleLarge),
        const SizedBox(height: 8),
        SegmentedButton<ExportFormat>(
          style: SegmentedButton.styleFrom(minimumSize: const Size(0, 48)),
          segments: const [
            ButtonSegment(value: ExportFormat.xlsx, label: Text('Excel')),
            ButtonSegment(value: ExportFormat.pdf, label: Text('PDF')),
          ],
          selected: {_format},
          onSelectionChanged: _busy
              ? null
              : (selected) => setState(() => _format = selected.first),
        ),
        const SizedBox(height: 8),
        Text(switch (_format) {
          ExportFormat.xlsx =>
            'Semua rincian: ringkasan, transaksi, item, shift, dan stok.',
          ExportFormat.pdf => 'Ringkasan saja, ukuran A4.',
        }),
        const SizedBox(height: 24),
        const InfoCard('Laporan hanya berisi data dari perangkat ini.'),
        const SizedBox(height: 24),
        if (_busy) ...[
          const _Preparing(),
          const SizedBox(height: 16),
        ],
        FilledButton.icon(
          onPressed: _busy ? null : () => _export(ExportMethod.simpan),
          style: buttonStyle,
          icon: const Icon(Icons.download),
          label: const Text('Simpan ke perangkat'),
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: _busy ? null : () => _export(ExportMethod.bagikan),
          style: buttonStyle,
          icon: const Icon(Icons.share),
          label: const Text('Bagikan'),
        ),
      ],
    );
  }
}

class _Preparing extends StatelessWidget {
  const _Preparing();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      liveRegion: true,
      child: const Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox.square(
              dimension: 24, child: CircularProgressIndicator(strokeWidth: 3)),
          SizedBox(width: 12),
          Flexible(child: Text('Menyiapkan laporan...')),
        ],
      ),
    );
  }
}
