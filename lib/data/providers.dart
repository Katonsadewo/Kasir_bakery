import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/time.dart';
import '../domain/availability.dart';
import 'app_database.dart';
import 'cart_provider.dart';
import 'export/report_export_service.dart';
import 'export/report_file_output.dart';
import 'repositories/auth_repository.dart';
import 'repositories/device_repository.dart';
import 'repositories/menu_repository.dart';
import 'repositories/report_repository.dart';
import 'repositories/sales_repository.dart';
import 'repositories/settings_repository.dart';
import 'repositories/shift_repository.dart';
import 'repositories/stock_repository.dart';

export '../domain/availability.dart';
export '../domain/menu.dart';
export 'cart_provider.dart';
export 'repositories/menu_repository.dart';

/// Jam aplikasi (epoch ms UTC); diganti di tes.
final clockProvider = Provider<int Function()>((ref) => nowMs);

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase(openAppConnection());
  ref.onDispose(db.close);
  return db;
});

final authRepositoryProvider = Provider<AuthRepository>((ref) => AuthRepository(
    ref.watch(databaseProvider),
    clock: ref.watch(clockProvider)));

final shiftRepositoryProvider =
    Provider<ShiftRepository>((ref) => ShiftRepository(
          ref.watch(databaseProvider),
          clock: ref.watch(clockProvider),
          waitForCart: () => ref.read(cartProvider.notifier).settled(),
        ));

final deviceRepositoryProvider =
    Provider<DeviceRepository>((ref) => DeviceRepository(
          ref.watch(databaseProvider),
          clock: ref.watch(clockProvider),
          waitForCart: () => ref.read(cartProvider.notifier).settled(),
        ));

/// Peran perangkat ini: kasir atau stok.
final deviceRoleProvider = StreamProvider<DeviceRole>(
    (ref) => ref.watch(deviceRepositoryProvider).watchRole());

final stockRepositoryProvider = Provider<StockRepository>((ref) =>
    StockRepository(ref.watch(databaseProvider),
        clock: ref.watch(clockProvider)));

final menuRepositoryProvider = Provider<MenuRepository>((ref) =>
    MenuRepository(ref.watch(databaseProvider),
        clock: ref.watch(clockProvider)));

final salesRepositoryProvider = Provider<SalesRepository>((ref) =>
    SalesRepository(ref.watch(databaseProvider),
        clock: ref.watch(clockProvider)));

final reportRepositoryProvider = Provider<ReportRepository>(
    (ref) => ReportRepository(ref.watch(databaseProvider),
        clock: ref.watch(clockProvider)));

/// Simpan dan bagikan berkas; diganti di tes.
final reportFileOutputProvider =
    Provider<ReportFileOutput>((ref) => const DeviceReportFileOutput());

/// Unduh laporan, khusus owner.
final reportExportServiceProvider = Provider<ReportExportService>((ref) =>
    ReportExportService(ref.watch(reportRepositoryProvider),
        ref.watch(reportFileOutputProvider)));

final settingsRepositoryProvider = Provider<SettingsRepository>(
    (ref) => SettingsRepository(ref.watch(databaseProvider)));

/// Tanggal bisnis hari ini (WIB), berganti sendiri lewat tengah malam.
/// Diperiksa tiap menit karena timer panjang berhenti saat perangkat tidur.
final businessDateProvider = Provider<String>((ref) {
  final now = ref.watch(clockProvider)();
  final untilMidnight = untilNextBusinessDate(now);
  const minute = Duration(minutes: 1);
  final timer = Timer(
      untilMidnight < minute ? untilMidnight : minute, ref.invalidateSelf);
  ref.onDispose(timer.cancel);
  return businessDateOf(now);
});

/// Stok sekarang per id stok, termasuk sisa yang terbawa, dalam urutan tampil.
final todayStockProvider = StreamProvider<Map<String, StockLevel>>((ref) => ref
    .watch(stockRepositoryProvider)
    .watchLevels(ref.watch(businessDateProvider)));

/// Stok yang perlu tampil di layar stok, per kelompok; null selama dimuat.
final stockSectionsProvider = Provider<List<StockSection>?>((ref) {
  final levels = ref.watch(todayStockProvider).valueOrNull;
  return levels == null ? null : stockSections(levels.values);
});

/// Id rasa yang ditandai habis hari ini. Mengubahnya lewat
/// [StockRepository.setFlavorSoldOut].
final soldOutFlavorsProvider = StreamProvider<Set<String>>((ref) => ref
    .watch(stockRepositoryProvider)
    .watchSoldOut(ref.watch(businessDateProvider)));

/// Laporan satu tanggal bisnis, khusus owner. Ikut berubah bila datanya
/// berubah.
final dailyReportProvider =
    StreamProvider.autoDispose.family<DailyReport, String>((ref, businessDate) {
  final user = ref.watch(sessionProvider);
  if (user == null) return const Stream.empty();
  return ref
      .watch(reportRepositoryProvider)
      .watchDaily(actor: user, businessDate: businessDate);
});

/// Transaksi hari ini dan dari shift yang masih terbuka, terbaru lebih dulu.
/// Owner melihat semua, kasir hanya shift miliknya.
final todaySalesProvider = StreamProvider.autoDispose<List<SaleSummary>>((ref) {
  final user = ref.watch(sessionProvider);
  if (user == null) return const Stream.empty();
  return ref.watch(salesRepositoryProvider).watchSales(
      viewer: user, businessDate: ref.watch(businessDateProvider));
});

/// Struk satu transaksi, berdasarkan id transaksi. Ikut berubah setelah void.
final receiptProvider =
    StreamProvider.autoDispose.family<Receipt, String>((ref, saleId) {
  final user = ref.watch(sessionProvider);
  if (user == null) return const Stream.empty();
  return ref.watch(salesRepositoryProvider).watchReceipt(saleId, viewer: user);
});

final storeNameProvider = StreamProvider<String>(
    (ref) => ref.watch(settingsRepositoryProvider).watchStoreName());

/// Semua pengguna, termasuk yang nonaktif.
final usersProvider =
    StreamProvider<List<User>>((ref) => ref.watch(authRepositoryProvider).watchUsers());

/// Owner aktif, untuk memilih siapa yang menyetujui dengan PIN.
final activeOwnersProvider = Provider<List<User>>((ref) => [
      for (final user in ref.watch(usersProvider).valueOrNull ?? const <User>[])
        if (user.isOwner && user.isActive) user,
    ]);

final openShiftProvider = StreamProvider<ShiftWithUser?>(
    (ref) => ref.watch(shiftRepositoryProvider).watchOpenShift());

/// Stok yang sisanya wajib diisi saat menutup shift [shiftId].
final stockItemsToCountProvider = FutureProvider.autoDispose
    .family<List<StockItemName>, String>((ref, shiftId) =>
        ref.watch(shiftRepositoryProvider).stockItemsToCount(shiftId));

final shiftHistoryProvider = StreamProvider.autoDispose<List<ShiftWithUser>>((ref) {
  final user = ref.watch(sessionProvider);
  if (user == null) return Stream.value(const []);
  return ref.watch(shiftRepositoryProvider).watchHistory(user);
});

/// Pengguna yang sedang login; null berarti aplikasi terkunci.
final sessionProvider = NotifierProvider<SessionNotifier, User?>(SessionNotifier.new);

class SessionNotifier extends Notifier<User?> {
  @override
  User? build() => null;

  void start(User user) => state = user;
  void lock() => state = null;
}

/// Menu lengkap untuk layar Menu dan harga, termasuk yang berhenti dijual.
/// Mengubahnya lewat [MenuRepository]. Ikut berubah sendiri.
final fullMenuProvider = StreamProvider<FullMenu>(
    (ref) => ref.watch(menuRepositoryProvider).watch());

/// Menu yang dijual sekarang, untuk layar kasir dan stok.
final menuProvider = StreamProvider<MenuData>((ref) =>
    ref.watch(menuRepositoryProvider).watch().map((menu) => menu.forSale));
