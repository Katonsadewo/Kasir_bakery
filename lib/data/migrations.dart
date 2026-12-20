import 'package:drift/drift.dart';

import '../core/ids.dart';
import '../core/time.dart';
import 'app_database.dart';

/// Rasa awal saat versi 3 dibuat: kunci id, nama, warna. Sengaja tidak diambil
/// dari seed.dart, yang boleh berubah.
const _v3Colors = <(String, String, int)>[
  ('Donat Klasik/Gula halus', 'Gula halus', 0xFFF7F2E8),
  ('Donat Klasik/Susu vanila', 'Susu vanila', 0xFFF3DDB3),
  ('Donat Klasik/Susu coklat', 'Susu coklat', 0xFFC68642),
  ('Donat Klasik/Original', 'Original', 0xFFF3DDB3),
  ('Donat Topping/Meses coklat', 'Meses coklat', 0xFF4A2C1D),
  ('Donat Topping/Meses rainbow', 'Meses rainbow', 0xFFF29BB2),
  ('Donat Topping/Meses mint', 'Meses mint', 0xFF8FD3B6),
  ('Donat Topping/Lotus', 'Lotus', 0xFFC68642),
  ('Donat Topping/Kacang', 'Kacang', 0xFFE8843C),
  ('Donat Topping/Oreo', 'Oreo', 0xFF2B2B2B),
  ('Donat Topping/Almond', 'Almond', 0xFFF3DDB3),
  ('Donat Topping/Keju', 'Keju', 0xFFF2B93B),
  ('Donat Topping/Chocomaltine', 'Chocomaltine', 0xFF7B4A2E),
  ('Donat Topping/Pistacio', 'Pistacio', 0xFF8DB255),
  ('Bomboloni Classic/Vanila', 'Vanila', 0xFFF8E08E),
  ('Bomboloni Classic/Coklat', 'Coklat', 0xFF7B4A2E),
  ('Bomboloni Classic/Strawberry', 'Strawberry', 0xFFD64545),
  ('Bomboloni Premium/Cream cheese', 'Cream cheese', 0xFFF7F2E8),
  ('Bomboloni Premium/Double choco', 'Double choco', 0xFF4A2C1D),
  ('Bomboloni Premium/Lotus', 'Lotus', 0xFFC68642),
  ('Bomboloni Premium/Pistachio kunafa', 'Pistachio kunafa', 0xFF4F7F4B),
];

/// Warna versi 3 untuk rasa selain rasa awal: Karamel.
const _v3DefaultColor = 0xFFC68642;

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

/// Versi 2 -> 3: kategori menjadi pemilik stok induk, rasa punya warna, dan
/// transaksi boleh tanpa stok induk. Lihat [migrateToV2] untuk cara kerjanya.
Future<void> migrateToV3(AppDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');

  await db.transaction(() async {
    final donat = menuId('category', 'Donat');
    final bomboloni = menuId('category', 'Bomboloni');
    final now = nowMs();

    await db.customStatement('CREATE TABLE "categories" ("id" TEXT NOT NULL, '
        '"name" TEXT NOT NULL, '
        '"stock_item_id" TEXT NULL REFERENCES stock_items (id), '
        '"separate_tabs" INTEGER NOT NULL DEFAULT 0 '
        'CHECK ("separate_tabs" IN (0, 1)), '
        '"is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), '
        '"sort_order" INTEGER NOT NULL DEFAULT 0, '
        '"created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
        'PRIMARY KEY ("id"))');
    await db.customStatement(
        'INSERT INTO categories (id, name, stock_item_id, separate_tabs, '
        'sort_order, created_at, updated_at) '
        "VALUES (?1, 'Donat', ?3, 1, 0, ?5, ?5), "
        "(?2, 'Bomboloni', ?4, 0, 1, ?5, ?5)",
        [
          donat,
          bomboloni,
          menuId('stock', 'Donat'),
          menuId('stock', 'Bomboloni'),
          now,
        ]);

    await _rebuild(
      db,
      table: 'products',
      columns: '"id" TEXT NOT NULL, "kind" TEXT NOT NULL, '
          '"category_id" TEXT NULL REFERENCES categories (id), '
          '"name" TEXT NOT NULL, "price" INTEGER NOT NULL, '
          '"photo_path" TEXT NULL, '
          '"is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), '
          '"sort_order" INTEGER NOT NULL DEFAULT 0, '
          '"created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
          'PRIMARY KEY ("id"), '
          "CHECK ((kind = 'single') = (category_id IS NOT NULL))",
      // Versi 2 hanya mengenal dua stok induk.
      copy: 'INSERT INTO new_products (rowid, id, kind, category_id, name, '
          'price, photo_path, is_active, sort_order, created_at, updated_at) '
          "SELECT rowid, id, kind, CASE WHEN kind <> 'single' THEN NULL "
          'WHEN stock_item_id = ?3 THEN ?2 ELSE ?1 END, '
          'name, price, photo_path, is_active, sort_order, created_at, '
          'updated_at FROM products',
      args: [donat, bomboloni, menuId('stock', 'Bomboloni')],
    );

    await _rebuild(
      db,
      table: 'flavors',
      columns: '"id" TEXT NOT NULL, '
          '"product_id" TEXT NOT NULL REFERENCES products (id), '
          '"name" TEXT NOT NULL, "color" INTEGER NOT NULL, '
          '"is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), '
          '"sort_order" INTEGER NOT NULL DEFAULT 0, '
          '"created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
          'PRIMARY KEY ("id")',
      copy: 'INSERT INTO new_flavors (rowid, id, product_id, name, color, '
          'is_active, sort_order, created_at, updated_at) '
          'SELECT rowid, id, product_id, name, ?1, is_active, sort_order, '
          'created_at, updated_at FROM flavors',
      args: [_v3DefaultColor],
      indexes: const [
        'CREATE INDEX idx_flavors_product_active '
            'ON flavors (product_id, is_active)',
      ],
    );
    // Id rasa versi paling awal acak, jadi namanya ikut dicocokkan.
    for (final (key, name, color) in _v3Colors) {
      await db.customStatement(
          'UPDATE flavors SET color = ?1 '
          'WHERE id = ?2 OR lower(trim(name)) = lower(?3)',
          [color, menuId('flavor', key), name]);
    }

    await _rebuild(
      db,
      table: 'sale_item_flavors',
      columns: '"id" TEXT NOT NULL, '
          '"sale_item_id" TEXT NOT NULL REFERENCES sale_items (id), '
          '"flavor_id" TEXT NOT NULL REFERENCES flavors (id), '
          '"flavor_name" TEXT NOT NULL, '
          '"stock_item_id" TEXT NULL REFERENCES stock_items (id), '
          '"qty" INTEGER NOT NULL, PRIMARY KEY ("id")',
      copy: 'INSERT INTO new_sale_item_flavors (rowid, id, sale_item_id, '
          'flavor_id, flavor_name, stock_item_id, qty) '
          'SELECT rowid, id, sale_item_id, flavor_id, flavor_name, '
          'stock_item_id, qty FROM sale_item_flavors',
      args: const [],
      indexes: const [
        'CREATE INDEX idx_sif_sale_item ON sale_item_flavors (sale_item_id)',
        'CREATE INDEX idx_sif_flavor ON sale_item_flavors (flavor_id)',
      ],
    );

    await db.customStatement('PRAGMA user_version = 3');
  });
}

/// Versi 3 -> 4: harga satuan pindah dari sub kategori ke rasa, dan sub
/// kategori memakai nama pendek. SQL tetap; lihat [migrateToV2].
Future<void> migrateToV4(AppDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');

  await db.transaction(() async {
    // Sebelum products diubah, karena harganya diambil dari sana.
    await _rebuild(
      db,
      table: 'flavors',
      columns: '"id" TEXT NOT NULL, '
          '"product_id" TEXT NOT NULL REFERENCES products (id), '
          '"name" TEXT NOT NULL, "price" INTEGER NOT NULL, '
          '"color" INTEGER NOT NULL, '
          '"is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), '
          '"sort_order" INTEGER NOT NULL DEFAULT 0, '
          '"created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
          'PRIMARY KEY ("id")',
      copy: 'INSERT INTO new_flavors (rowid, id, product_id, name, price, '
          'color, is_active, sort_order, created_at, updated_at) '
          'SELECT f.rowid, f.id, f.product_id, f.name, p.price, f.color, '
          'f.is_active, f.sort_order, f.created_at, f.updated_at '
          'FROM flavors f LEFT JOIN products p ON p.id = f.product_id',
      args: const [],
      indexes: const [
        'CREATE INDEX idx_flavors_product_active '
            'ON flavors (product_id, is_active)',
      ],
    );

    // "Donat Topping" di kategori "Donat" menjadi "Topping". Nama yang tidak
    // diawali nama kategorinya tetap.
    await _rebuild(
      db,
      table: 'products',
      columns: '"id" TEXT NOT NULL, "kind" TEXT NOT NULL, '
          '"category_id" TEXT NULL REFERENCES categories (id), '
          '"name" TEXT NOT NULL, "price" INTEGER NULL, '
          '"photo_path" TEXT NULL, '
          '"is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), '
          '"sort_order" INTEGER NOT NULL DEFAULT 0, '
          '"created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
          'PRIMARY KEY ("id"), '
          "CHECK ((kind = 'single') = (category_id IS NOT NULL)), "
          "CHECK ((kind = 'bundle') = (price IS NOT NULL))",
      copy: 'INSERT INTO new_products (rowid, id, kind, category_id, name, '
          'price, photo_path, is_active, sort_order, created_at, updated_at) '
          'SELECT p.rowid, p.id, p.kind, p.category_id, '
          'CASE WHEN lower(substr(p.name, 1, length(c.name) + 1)) = '
          "lower(c.name || ' ') THEN substr(p.name, length(c.name) + 2) "
          'ELSE p.name END, '
          "CASE WHEN p.kind = 'bundle' THEN p.price END, "
          'p.photo_path, p.is_active, p.sort_order, p.created_at, p.updated_at '
          'FROM products p LEFT JOIN categories c ON c.id = p.category_id',
      args: const [],
    );

    await db.customStatement('PRAGMA user_version = 4');
  });
}

/// Versi 4 -> 5: stok terbawa ke hari berikutnya, dan tiap rasa di menu lain
/// punya stok sendiri. SQL tetap; lihat [migrateToV2].
///
/// Stok induk yang sudah ada hanya menghitung catatan mulai [today], jadi
/// stoknya tetap sama dengan menurut aturan lama. Bila catatan terakhir lebih
/// lama dari itu, mulai sehari setelahnya: hasilnya sama, dan tetap benar bila
/// jam perangkat kebetulan terlalu maju. Tidak ada catatan lama yang diubah
/// atau ditambah.
Future<void> migrateToV5(AppDatabase db, {required String today}) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');

  await db.transaction(() async {
    final now = nowMs();
    final last = (await db
            .customSelect('SELECT MAX(d) AS d FROM ('
                'SELECT MAX(business_date) AS d FROM sales '
                'UNION ALL SELECT MAX(business_date) FROM stock_days)')
            .getSingle())
        .readNullable<String>('d');
    final afterLast = last == null ? today : addDays(last, 1);
    final carryFrom = afterLast.compareTo(today) < 0 ? afterLast : today;

    await _rebuild(
      db,
      table: 'stock_items',
      columns: '"id" TEXT NOT NULL, "name" TEXT NOT NULL, '
          '"carry_from" TEXT NULL, '
          '"is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), '
          '"sort_order" INTEGER NOT NULL DEFAULT 0, '
          '"created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
          'PRIMARY KEY ("id")',
      copy: 'INSERT INTO new_stock_items (rowid, id, name, carry_from, '
          'is_active, sort_order, created_at, updated_at) '
          'SELECT rowid, id, name, ?1, is_active, sort_order, created_at, '
          'updated_at FROM stock_items',
      args: [carryFrom],
    );

    await _rebuild(
      db,
      table: 'flavors',
      columns: '"id" TEXT NOT NULL, '
          '"product_id" TEXT NOT NULL REFERENCES products (id), '
          '"stock_item_id" TEXT NULL REFERENCES stock_items (id), '
          '"name" TEXT NOT NULL, "price" INTEGER NOT NULL, '
          '"color" INTEGER NOT NULL, '
          '"is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), '
          '"sort_order" INTEGER NOT NULL DEFAULT 0, '
          '"created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
          'PRIMARY KEY ("id")',
      copy: 'INSERT INTO new_flavors (rowid, id, product_id, name, price, '
          'color, is_active, sort_order, created_at, updated_at) '
          'SELECT rowid, id, product_id, name, price, color, is_active, '
          'sort_order, created_at, updated_at FROM flavors',
      args: const [],
      indexes: const [
        'CREATE INDEX idx_flavors_product_active '
            'ON flavors (product_id, is_active)',
      ],
    );

    final flavors = await db
        .customSelect('SELECT f.id, f.name AS flavor, p.name AS subcategory, '
            'c.name AS category, c.separate_tabs FROM flavors f '
            'JOIN products p ON p.id = f.product_id '
            'JOIN categories c ON c.id = p.category_id '
            'WHERE c.stock_item_id IS NULL '
            'ORDER BY c.sort_order, p.sort_order, f.sort_order')
        .get();
    for (final row in flavors) {
      final id = row.read<String>('id');
      var label = _v5Prefixed(
          row.read<String>('subcategory'), row.read<String>('flavor'));
      if (!row.read<bool>('separate_tabs')) {
        label = _v5Prefixed(row.read<String>('category'), label);
      }
      final stockItemId = menuId('stock', id);
      await db.customStatement(
          'INSERT INTO stock_items (id, name, created_at, updated_at) '
          'VALUES (?1, ?2, ?3, ?3)',
          [stockItemId, label, now]);
      await db.customStatement(
          'UPDATE flavors SET stock_item_id = ?1 WHERE id = ?2',
          [stockItemId, id]);
    }

    await _rebuild(
      db,
      table: 'sale_item_flavors',
      columns: '"id" TEXT NOT NULL, '
          '"sale_item_id" TEXT NOT NULL REFERENCES sale_items (id), '
          '"flavor_id" TEXT NOT NULL REFERENCES flavors (id), '
          '"flavor_name" TEXT NOT NULL, '
          '"stock_item_id" TEXT NULL REFERENCES stock_items (id), '
          '"business_date" TEXT NOT NULL, '
          '"qty" INTEGER NOT NULL, PRIMARY KEY ("id")',
      copy: 'INSERT INTO new_sale_item_flavors (rowid, id, sale_item_id, '
          'flavor_id, flavor_name, stock_item_id, business_date, qty) '
          'SELECT x.rowid, x.id, x.sale_item_id, x.flavor_id, x.flavor_name, '
          'x.stock_item_id, s.business_date, x.qty FROM sale_item_flavors x '
          'LEFT JOIN sale_items i ON i.id = x.sale_item_id '
          'LEFT JOIN sales s ON s.id = i.sale_id',
      args: const [],
      indexes: const [
        'CREATE INDEX idx_sif_sale_item ON sale_item_flavors (sale_item_id)',
        'CREATE INDEX idx_sif_flavor ON sale_item_flavors (flavor_id)',
        'CREATE INDEX idx_sif_stock_date '
            'ON sale_item_flavors (stock_item_id, business_date, qty)',
      ],
    );

    await _rebuild(
      db,
      table: 'stock_days',
      columns: '"id" TEXT NOT NULL, '
          '"stock_item_id" TEXT NOT NULL REFERENCES stock_items (id), '
          '"business_date" TEXT NOT NULL, '
          '"produced_qty" INTEGER NOT NULL DEFAULT 0, '
          '"discarded_qty" INTEGER NOT NULL DEFAULT 0, '
          '"leftover_qty" INTEGER NULL, "adjustment_qty" INTEGER NULL, '
          '"device_id" TEXT NOT NULL, "created_at" INTEGER NOT NULL, '
          'PRIMARY KEY ("id")',
      copy: 'INSERT INTO new_stock_days (rowid, id, stock_item_id, '
          'business_date, produced_qty, leftover_qty, device_id, created_at) '
          'SELECT rowid, id, stock_item_id, business_date, produced_qty, '
          'leftover_qty, device_id, created_at FROM stock_days',
      args: const [],
      indexes: const [
        'CREATE INDEX idx_stock_days_item_date '
            'ON stock_days (stock_item_id, business_date)',
      ],
    );

    await db.customStatement('PRAGMA user_version = 5');
  });
}

/// Aturan label rasa saat versi 5 dibuat; lihat flavorLabel di menu.dart.
String _v5Prefixed(String prefix, String name) {
  String key(String text) =>
      '${text.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase()} ';
  return key(name).startsWith(key(prefix)) ? name : '$prefix $name';
}

/// Versi 5 -> 6: bentuk gambar rasa per kategori. SQL tetap; lihat
/// [migrateToV2]. Kategori bawaan dikenali dari id-nya karena namanya bisa sudah
/// diganti; bentuk kategori lain dipilih owner.
Future<void> migrateToV6(AppDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');

  await db.transaction(() async {
    await _rebuild(
      db,
      table: 'categories',
      columns: '"id" TEXT NOT NULL, "name" TEXT NOT NULL, '
          '"stock_item_id" TEXT NULL REFERENCES stock_items (id), '
          '"separate_tabs" INTEGER NOT NULL DEFAULT 0 '
          'CHECK ("separate_tabs" IN (0, 1)), '
          '"shape" TEXT NOT NULL DEFAULT \'other\', '
          '"is_active" INTEGER NOT NULL DEFAULT 1 CHECK ("is_active" IN (0, 1)), '
          '"sort_order" INTEGER NOT NULL DEFAULT 0, '
          '"created_at" INTEGER NOT NULL, "updated_at" INTEGER NOT NULL, '
          'PRIMARY KEY ("id")',
      copy: 'INSERT INTO new_categories (rowid, id, name, stock_item_id, '
          'separate_tabs, shape, is_active, sort_order, created_at, updated_at) '
          'SELECT rowid, id, name, stock_item_id, separate_tabs, '
          "CASE id WHEN ?1 THEN 'donut' WHEN ?2 THEN 'filled' ELSE 'other' END, "
          'is_active, sort_order, created_at, updated_at FROM categories',
      args: [menuId('category', 'Donat'), menuId('category', 'Bomboloni')],
    );
    await db.customStatement('PRAGMA user_version = 6');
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
