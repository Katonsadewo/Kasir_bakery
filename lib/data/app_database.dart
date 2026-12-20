import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../core/time.dart';
import 'migrations.dart';
import 'seed.dart';
import 'tables.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [
  Users,
  StockItems,
  Categories,
  Products,
  Flavors,
  BundleItems,
  Shifts,
  Sales,
  SaleItems,
  SaleItemFlavors,
  Payments,
  StockDays,
  FlavorMarks,
  AuditLog,
  SyncOutbox,
  AppSettings,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e, {int Function() clock = nowMs}) : _now = clock;

  final int Function() _now;

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) async {
          await m.createAll();
          await seedInitialData(this);
        },
        onUpgrade: (m, from, to) async {
          if (from < 2) await migrateToV2(this);
          if (from < 3) await migrateToV3(this);
          if (from < 4) await migrateToV4(this);
          if (from < 5) await migrateToV5(this, today: businessDateOf(_now()));
          if (from < 6) await migrateToV6(this);
        },
        beforeOpen: (details) async {
          await customStatement('PRAGMA foreign_keys = ON');
        },
      );
}

QueryExecutor openAppConnection() {
  return LazyDatabase(() async {
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'kasir_donat.sqlite'));
    return NativeDatabase.createInBackground(file);
  });
}
