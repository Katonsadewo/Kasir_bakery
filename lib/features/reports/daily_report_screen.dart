import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/time.dart';
import '../../core/widgets/info_card.dart';
import '../../core/widgets/load_error.dart';
import '../../data/providers.dart';
import '../../data/repositories/auth_repository.dart';
import '../../data/repositories/device_repository.dart';
import 'download_report_screen.dart';
import 'report_dates.dart';
import 'report_sections.dart';

/// Laporan satu tanggal bisnis, khusus owner.
class DailyReportScreen extends ConsumerStatefulWidget {
  const DailyReportScreen({super.key});

  @override
  ConsumerState<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends ConsumerState<DailyReportScreen> {
  /// Tetap walau hari berganti, supaya angkanya tidak hilang selagi dibaca.
  late String _date = ref.read(businessDateProvider);

  Future<void> _pickDate(String today) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.parse(_date),
      firstDate: DateTime.parse(firstReportDate),
      lastDate: DateTime.parse(today),
      currentDate: DateTime.parse(today),
    );
    if (picked != null && mounted) {
      setState(() => _date = businessDateFrom(picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    // Saat terkunci atau berganti pengguna, angkanya langsung disembunyikan.
    final isOwner = ref.watch(sessionProvider)?.isOwner ?? false;
    final today = ref.watch(businessDateProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Laporan harian')),
      body: !isOwner
          ? const Center(child: Text('Laporan hanya untuk owner.'))
          : SafeArea(
              child: Column(
                children: [
                  _DateBar(
                    date: _date,
                    isToday: _date == today,
                    onPrevious: _date.compareTo(firstReportDate) > 0
                        ? () => setState(() => _date = addDays(_date, -1))
                        : null,
                    onNext: _date.compareTo(today) < 0
                        ? () => setState(() => _date = addDays(_date, 1))
                        : null,
                    onPick: () => _pickDate(today),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => const DownloadReportScreen())),
                    style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48)),
                    icon: const Icon(Icons.download),
                    label: const Text('Unduh laporan'),
                  ),
                  const SizedBox(height: 4),
                  Expanded(child: _report()),
                ],
              ),
            ),
    );
  }

  Widget _report() {
    final provider = dailyReportProvider(_date);
    final isStockDevice =
        ref.watch(deviceRoleProvider).valueOrNull == DeviceRole.stock;
    return ref.watch(provider).when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) =>
              LoadError(error: e, onRetry: () => ref.invalidate(provider)),
          data: (report) => ReportBody(
            // Kembali ke atas saat pindah tanggal.
            key: ValueKey(report.businessDate),
            report: report,
            notices: [
              if (isStockDevice)
                const InfoCard(
                  'Laporan ini hanya berisi data dari perangkat ini. '
                  'Penjualan di perangkat kasir tidak terlihat di sini.',
                  title: 'Perangkat stok',
                ),
              if (report.hasOpenShift)
                const InfoCard('Masih ada shift terbuka, jadi angka penjualan '
                    'dan sisa donat belum final.'),
            ],
          ),
        );
  }
}

class _DateBar extends StatelessWidget {
  const _DateBar({
    required this.date,
    required this.isToday,
    required this.onPrevious,
    required this.onNext,
    required this.onPick,
  });

  final String date;
  final bool isToday;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final label = formatBusinessDate(date);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        children: [
          IconButton(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            tooltip: 'Hari sebelumnya',
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: TextButton.icon(
              onPressed: onPick,
              style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
              icon: const Icon(Icons.calendar_today_outlined),
              label: Text(isToday ? 'Hari ini, $label' : label,
                  textAlign: TextAlign.center),
            ),
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            tooltip: 'Hari berikutnya',
            onPressed: onNext,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}
