import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_database.dart';
import 'repositories/auth_repository.dart';
import 'repositories/shift_repository.dart';

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase(openAppConnection());
  ref.onDispose(db.close);
  return db;
});

final authRepositoryProvider =
    Provider<AuthRepository>((ref) => AuthRepository(ref.watch(databaseProvider)));

final shiftRepositoryProvider =
    Provider<ShiftRepository>((ref) => ShiftRepository(ref.watch(databaseProvider)));

/// Semua pengguna, termasuk yang nonaktif.
final usersProvider =
    StreamProvider<List<User>>((ref) => ref.watch(authRepositoryProvider).watchUsers());

final openShiftProvider = StreamProvider<ShiftWithUser?>(
    (ref) => ref.watch(shiftRepositoryProvider).watchOpenShift());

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

/// Satu jenis satuan beserta rasanya.
class SingleWithFlavors {
  SingleWithFlavors(this.product, this.flavors);
  final Product product;
  final List<Flavor> flavors;
}

/// Satu paket beserta isinya (nama jenis dan jumlah).
class BundleWithItems {
  BundleWithItems(this.product, this.items);
  final Product product;
  final List<({String name, int qty})> items;
}

class MenuData {
  MenuData(this.singles, this.bundles);
  final List<SingleWithFlavors> singles;
  final List<BundleWithItems> bundles;
}

final menuProvider = FutureProvider<MenuData>((ref) async {
  final db = ref.watch(databaseProvider);
  final products = await (db.select(db.products)
        ..where((t) => t.isActive.equals(true))
        ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
      .get();
  final flavors = await (db.select(db.flavors)
        ..where((t) => t.isActive.equals(true))
        ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
      .get();
  final items = await db.select(db.bundleItems).get();
  final byId = {for (final p in products) p.id: p};

  final singles = [
    for (final p in products.where((p) => p.kind == 'single'))
      SingleWithFlavors(p, flavors.where((f) => f.productId == p.id).toList()),
  ];
  final bundles = [
    for (final p in products.where((p) => p.kind == 'bundle'))
      BundleWithItems(p, [
        for (final i in items.where((i) => i.bundleId == p.id))
          (name: byId[i.productId]!.name, qty: i.qty),
      ]),
  ];
  return MenuData(singles, bundles);
});
