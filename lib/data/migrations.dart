import 'package:drift/drift.dart';

import '../core/ids.dart';
import '../core/time.dart';
import 'app_database.dart';

/// Versi 1 -> 2: stok per rasa menjadi stok per induk (Donat, Bomboloni), dan
/// rasa bisa ditandai habis.
///
/// Skemanya ditulis sebagai SQL tetap, bukan dari tables.dart, supaya langkah
/// ini tidak ikut berubah saat skema versi berikutnya dibuat.
Future<void> migrateToV2(AppDatabase db) async {
  // Tabel yang dirujuk tabel lain dibuat ulang. PRAGMA ini tidak berlaku di
  // dalam transaksi; dinyalakan lagi di beforeOpen.
  await db.customStatement('PRAGMA foreign_keys = OFF');

  await db.transaction(() async {
    final donat = menuId('stock', 'Donat');
    final bomboloni = menuId('stock', 'Bomboloni');
    final now = nowMs();

    await db.customStatement(
        'CREATE TABLE "stock_items" ("id" TEXT NOT NULL, '
        '"name" TEXT NOT NULL, '
        '"is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), '
        '"sort_order" INTEGER NOT NULL DEFAULT 0, '
        '"created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
        'PRIMARY KEY ("id"))');
    await db.customStatement(
        'INSERT INTO stock_items (id, name, sort_order, created_at, updated_at) '
        "VALUES (?1, 'Donat', 0, ?3, ?3), (?2, 'Bomboloni', 1, ?3, ?3)",
        [donat, bomboloni, now]);

    await _rebuild(
      db,
      table: 'products',
      columns: '"id" TEXT NOT NULL, "kind" TEXT NOT NULL, '
          '"stock_item_id" TEXT NULL REFERENCES stock_items (id), '
          '"name" TEXT NOT NULL, "price" INTEGER NOT NULL, '
          '"photo_path" TEXT NULL, '
          '"is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), '
          '"sort_order" INTEGER NOT NULL DEFAULT 0, '
          '"created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
          'PRIMARY KEY ("id"), '
          "CHECK ((kind = 'single') = (stock_item_id IS NOT NULL))",
      // Id menu versi awal acak, jadi namanya ikut diperiksa. Semua jenis
      // satuan lain adalah donat, supaya tidak ada yang tanpa stok induk.
      copy: 'INSERT INTO new_products (rowid, id, kind, stock_item_id, name, '
          'price, photo_path, is_active, sort_order, created_at, updated_at) '
          "SELECT rowid, id, kind, CASE WHEN kind <> 'single' THEN NULL "
          "WHEN id IN (?3, ?4) OR name LIKE '%bomboloni%' THEN ?2 ELSE ?1 END, "
          'name, price, photo_path, is_active, sort_order, created_at, '
          'updated_at FROM products',
      args: [
        donat,
        bomboloni,
        menuId('single', 'Bomboloni Classic'),
        menuId('single', 'Bomboloni Premium'),
      ],
    );

    // Stok induk tiap rasa. LEFT JOIN dan COALESCE supaya tidak ada baris
    // transaksi atau stok yang terbuang.
    const itemOf = 'LEFT JOIN flavors f ON f.id = x.flavor_id '
        'LEFT JOIN products p ON p.id = f.product_id';

    await _rebuild(
      db,
      table: 'sale_item_flavors',
      columns: '"id" TEXT NOT NULL, '
          '"sale_item_id" TEXT NOT NULL REFERENCES sale_items (id), '
          '"flavor_id" TEXT NOT NULL REFERENCES flavors (id), '
          '"flavor_name" TEXT NOT NULL, '
          '"stock_item_id" TEXT NOT NULL REFERENCES stock_items (id), '
          '"qty" INTEGER NOT NULL, PRIMARY KEY ("id")',
      copy: 'INSERT INTO new_sale_item_flavors (rowid, id, sale_item_id, '
          'flavor_id, flavor_name, stock_item_id, qty) '
          'SELECT x.rowid, x.id, x.sale_item_id, x.flavor_id, x.flavor_name, '
          'COALESCE(p.stock_item_id, ?1), x.qty '
          'FROM sale_item_flavors x $itemOf',
      args: [donat],
      indexes: const [
        'CREATE INDEX idx_sif_sale_item ON sale_item_flavors (sale_item_id)',
        'CREATE INDEX idx_sif_flavor ON sale_item_flavors (flavor_id)',
      ],
    );

    // Sisa akhir hari: entri terbaru tiap rasa per tanggal, lalu dijumlahkan
    // per induk. Waktu dan perangkatnya dari entri yang paling akhir.
    final leftovers = await db.customSelect(
      '''
      SELECT stock_item_id, business_date, SUM(leftover_qty) AS qty,
        MAX(created_at) AS created_at, device_id
      FROM (
        SELECT COALESCE(p.stock_item_id, ?1) AS stock_item_id,
          x.business_date, x.leftover_qty, x.created_at, x.device_id,
          ROW_NUMBER() OVER (PARTITION BY x.flavor_id, x.business_date
            ORDER BY x.created_at DESC, x.rowid DESC) AS n
        FROM stock_days x $itemOf
        WHERE x.leftover_qty IS NOT NULL
      )
      WHERE n = 1
      GROUP BY stock_item_id, business_date
      ORDER BY created_at, stock_item_id
      ''',
      variables: [Variable.withString(donat)],
    ).get();

    await _rebuild(
      db,
      table: 'stock_days',
      columns: '"id" TEXT NOT NULL, '
          '"stock_item_id" TEXT NOT NULL REFERENCES stock_items (id), '
          '"business_date" TEXT NOT NULL, '
          '"produced_qty" INTEGER NOT NULL DEFAULT 0, '
          '"leftover_qty" INTEGER NULL, "device_id" TEXT NOT NULL, '
          '"created_at" INTEGER NOT NULL, PRIMARY KEY ("id")',
      copy: 'INSERT INTO new_stock_days (rowid, id, stock_item_id, '
          'business_date, produced_qty, device_id, created_at) '
          'SELECT x.rowid, x.id, COALESCE(p.stock_item_id, ?1), '
          'x.business_date, x.produced_qty, x.device_id, x.created_at '
          'FROM stock_days x $itemOf '
          'WHERE x.leftover_qty IS NULL OR x.produced_qty <> 0',
      args: [donat],
      indexes: const [
        'CREATE INDEX idx_stock_days_item_date '
            'ON stock_days (stock_item_id, business_date)',
      ],
    );
    for (final row in leftovers) {
      await db.customStatement(
          'INSERT INTO stock_days (id, stock_item_id, business_date, '
          'leftover_qty, device_id, created_at) VALUES (?, ?, ?, ?, ?, ?)',
          [
            newId(),
            row.read<String>('stock_item_id'),
            row.read<String>('business_date'),
            row.read<int>('qty'),
            row.read<String>('device_id'),
            row.read<int>('created_at'),
          ]);
    }

    await db.customStatement('CREATE TABLE "flavor_marks" ("id" TEXT NOT NULL, '
        '"flavor_id" TEXT NOT NULL REFERENCES flavors (id), '
        '"business_date" TEXT NOT NULL, "status" TEXT NOT NULL, '
        '"user_id" TEXT NOT NULL REFERENCES users (id), '
        '"device_id" TEXT NOT NULL, "created_at" INTEGER NOT NULL, '
        'PRIMARY KEY ("id"))');
    await db.customStatement('CREATE INDEX idx_flavor_marks_date_flavor '
        'ON flavor_marks (business_date, flavor_id)');

    // Drift baru menulis versinya setelah ini selesai. Ditulis juga di sini
    // supaya ikut transaksi: bila aplikasi mati tepat setelah commit, migrasi
    // tidak dijalankan dua kali.
    await db.customStatement('PRAGMA user_version = 2');
  });
}

/// Membuat ulang [table] dengan [columns] baru. [copy] menyalin isinya ke
/// new_[table]; rowid ikut disalin karena menentukan urutan tampil.
Future<void> _rebuild(
  AppDatabase db, {
  required String table,
  required String columns,
  required String copy,
  required List<Object?> args,
  List<String> indexes = const [],
}) async {
  await db.customStatement('CREATE TABLE "new_$table" ($columns)');
  await db.customStatement(copy, args);
  // Indeks lama ikut terhapus.
  await db.customStatement('DROP TABLE "$table"');
  await db.customStatement('ALTER TABLE "new_$table" RENAME TO "$table"');
  for (final index in indexes) {
    await db.customStatement(index);
  }
}
