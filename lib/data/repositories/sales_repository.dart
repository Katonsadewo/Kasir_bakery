import 'dart:convert';

import 'package:drift/drift.dart';

import '../../core/app_exception.dart';
import '../../core/ids.dart';
import '../../core/time.dart';
import '../../domain/cart.dart';
import '../app_database.dart';
import 'auth_repository.dart';
import 'device_repository.dart';
import 'settings_repository.dart';
import 'stock_repository.dart';

/// Satu transaksi di daftar riwayat atau laporan.
class SaleSummary {
  const SaleSummary({
    required this.sale,
    required this.payment,
    required this.cashierName,
    required this.shift,
    required this.voidApprovedBy,
  });

  final Sale sale;
  final Payment payment;
  final String cashierName;
  final Shift shift;

  /// Nama owner yang menyetujui void; null bila tidak divoid.
  final String? voidApprovedBy;

  bool get isVoided => sale.status == 'voided';
  bool get isShiftOpen => shift.status == 'open';

  /// Void hanya selama shift transaksinya masih terbuka.
  bool get canVoid => !isVoided && isShiftOpen;
}

class ReceiptItem {
  const ReceiptItem(this.item, this.flavors, {required this.isBundle});

  final SaleItem item;
  final List<SaleItemFlavor> flavors;
  final bool isBundle;
}

class Receipt {
  const Receipt({
    required this.storeName,
    required this.summary,
    required this.items,
  });

  final String storeName;
  final SaleSummary summary;
  final List<ReceiptItem> items;

  Sale get sale => summary.sale;
  Payment get payment => summary.payment;
  String get cashierName => summary.cashierName;

  /// Null bila transaksinya tidak divoid.
  ReceiptVoid? get voided => summary.isVoided
      ? ReceiptVoid(
          reason: sale.voidReason!,
          approvedBy: summary.voidApprovedBy!,
          at: sale.voidedAt!,
        )
      : null;
}

class ReceiptVoid {
  const ReceiptVoid({
    required this.reason,
    required this.approvedBy,
    required this.at,
  });

  final String reason;

  /// Nama owner yang menyetujui.
  final String approvedBy;

  /// Epoch ms UTC.
  final int at;
}

/// Transaksi beserta pembayaran, kasir, shift, dan penyetuju void; terbaru
/// lebih dulu. Pembatasan hak akses menjadi tugas pemanggil.
Selectable<SaleSummary> saleSummaries(AppDatabase db, Expression<bool> where) {
  final approver = db.alias(db.users, 'approver');
  final query = db.select(db.sales).join([
    innerJoin(db.payments, db.payments.saleId.equalsExp(db.sales.id)),
    innerJoin(db.users, db.users.id.equalsExp(db.sales.cashierId)),
    innerJoin(db.shifts, db.shifts.id.equalsExp(db.sales.shiftId)),
    leftOuterJoin(approver, approver.id.equalsExp(db.sales.voidedBy)),
  ])
    ..where(where)
    ..orderBy([
      OrderingTerm.desc(db.sales.createdAt),
      OrderingTerm.desc(db.sales.rowId),
    ]);
  return query.map((row) => SaleSummary(
        sale: row.readTable(db.sales),
        payment: row.readTable(db.payments),
        cashierName: row.readTable(db.users).name,
        shift: row.readTable(db.shifts),
        voidApprovedBy: row.readTableOrNull(approver)?.name,
      ));
}

/// Isi transaksi yang memenuhi [where], per id transaksi, dalam urutan input.
/// Dua query saja, berapa pun jumlah transaksinya.
Future<Map<String, List<ReceiptItem>>> receiptItems(
    AppDatabase db, Expression<bool> where) async {
  final flavorRows = await (db.select(db.saleItemFlavors).join([
    innerJoin(
        db.saleItems, db.saleItems.id.equalsExp(db.saleItemFlavors.saleItemId),
        useColumns: false),
    innerJoin(db.sales, db.sales.id.equalsExp(db.saleItems.saleId),
        useColumns: false),
  ])
        ..where(where)
        ..orderBy([OrderingTerm.asc(db.saleItemFlavors.rowId)]))
      .get();
  final flavors = <String, List<SaleItemFlavor>>{};
  for (final row in flavorRows) {
    final flavor = row.readTable(db.saleItemFlavors);
    (flavors[flavor.saleItemId] ??= []).add(flavor);
  }

  final itemRows = await (db.select(db.saleItems).join([
    innerJoin(db.sales, db.sales.id.equalsExp(db.saleItems.saleId),
        useColumns: false),
    innerJoin(db.products, db.products.id.equalsExp(db.saleItems.productId)),
  ])
        ..where(where)
        ..orderBy([OrderingTerm.asc(db.saleItems.rowId)]))
      .get();
  final result = <String, List<ReceiptItem>>{};
  for (final row in itemRows) {
    final item = row.readTable(db.saleItems);
    (result[item.saleId] ??= []).add(ReceiptItem(
      item,
      flavors[item.id] ?? const [],
      isBundle: row.readTable(db.products).kind == 'bundle',
    ));
  }
  return result;
}

class SalesRepository {
  SalesRepository(this._db, {int Function() clock = nowMs})
      : _now = clock,
        _stock = StockRepository(_db, clock: clock),
        _settings = SettingsRepository(_db),
        _auth = AuthRepository(_db, clock: clock),
        _device = DeviceRepository(_db);

  final AppDatabase _db;
  final int Function() _now;
  final StockRepository _stock;
  final SettingsRepository _settings;
  final AuthRepository _auth;
  final DeviceRepository _device;

  /// Menyimpan transaksi: semua tersimpan atau tidak sama sekali. Harga, isi
  /// paket, dan stok diperiksa ulang di sini, tidak percaya pada tampilan.
  /// Mengembalikan id transaksi.
  Future<String> checkout({
    required User cashier,
    required Cart cart,
    required PaymentInput payment,
  }) {
    return _db.transaction(() async {
      final saved = await (_db.select(_db.sales)
            ..where((t) => t.id.equals(cart.id)))
          .getSingleOrNull();
      if (saved != null) return saved.id;

      await _device.requireCashier('menjual');
      if (cart.isEmpty) throw const AppException('Pesanan masih kosong.');
      final now = _now();
      final date = businessDateOf(now);

      final shift = await (_db.select(_db.shifts)
            ..where(
                (t) => t.status.equals('open') & t.userId.equals(cashier.id)))
          .getSingleOrNull();
      if (shift == null) {
        throw const AppException('Buka shift dulu sebelum menjual.');
      }

      final lines = await _verifiedLines(cart);
      await _validateStock(Cart(id: cart.id, lines: lines), date);

      final total = cart.total;
      final received = payment.cashReceived;
      if (payment.method == 'cash' && (received == null || received < total)) {
        throw const AppException('Uang diterima kurang dari total.');
      }

      final reference = payment.reference?.trim();

      final deviceId = await _settings.deviceId();
      await _db.into(_db.sales).insert(SalesCompanion.insert(
            id: cart.id,
            receiptNo: await _nextReceiptNo(deviceId, date),
            shiftId: shift.id,
            cashierId: cashier.id,
            deviceId: deviceId,
            businessDate: date,
            createdAt: now,
            subtotal: total,
            total: total,
            status: 'completed',
            note: Value(cart.note.isEmpty ? null : cart.note),
          ));
      for (final line in lines) {
        final itemId = newId();
        await _db.into(_db.saleItems).insert(SaleItemsCompanion.insert(
              id: itemId,
              saleId: cart.id,
              productId: line.productId,
              productName: line.productName,
              unitPrice: line.unitPrice,
              qty: line.qty,
              lineTotal: line.total,
            ));
        for (final f in line.flavors) {
          await _db
              .into(_db.saleItemFlavors)
              .insert(SaleItemFlavorsCompanion.insert(
                id: newId(),
                saleItemId: itemId,
                flavorId: f.flavorId,
                flavorName: f.name,
                qty: f.qty,
              ));
        }
      }
      await _db.into(_db.payments).insert(PaymentsCompanion.insert(
            id: newId(),
            saleId: cart.id,
            method: payment.method,
            amount: total,
            cashReceived: Value(received),
            changeAmount: Value(received == null ? null : received - total),
            reference: Value(reference == null || reference.isEmpty
                ? null
                : reference),
          ));
      await _settings.clearCartDraft();
      return cart.id;
    });
  }

  /// Transaksi tanggal [businessDate], ditambah semua transaksi dari shift
  /// yang masih terbuka (bisa dari kemarin bila lewat tengah malam). Owner
  /// melihat semua, kasir hanya shift miliknya.
  Stream<List<SaleSummary>> watchSales({
    required User viewer,
    required String businessDate,
  }) {
    final shown = _db.sales.businessDate.equals(businessDate) |
        _db.shifts.status.equals('open');
    final own = _db.shifts.userId.equals(viewer.id);
    return saleSummaries(_db, viewer.isOwner ? shown : shown & own).watch();
  }

  Future<Receipt> receiptOf(String saleId, {required User viewer}) async =>
      _receiptFrom(await _summaryOf(saleId).getSingleOrNull(), viewer);

  /// Seperti [receiptOf], dan ikut berubah setelah void atau tutup shift.
  Stream<Receipt> watchReceipt(String saleId, {required User viewer}) =>
      _summaryOf(saleId)
          .watchSingleOrNull()
          .asyncMap((summary) => _receiptFrom(summary, viewer));

  /// Membatalkan transaksi dengan persetujuan owner [ownerId] lewat [pin].
  /// Hanya sekali, dan hanya selama shift transaksinya masih terbuka. Stok dan
  /// kas ikut terkoreksi karena keduanya dihitung dari transaksi completed.
  Future<void> voidSale({
    required User actor,
    required String saleId,
    required String ownerId,
    required String pin,
    required String reason,
  }) async {
    final cleanReason = reason.trim();
    if (cleanReason.isEmpty) {
      throw const AppException('Alasan pembatalan wajib diisi.');
    }
    // Di luar transaksi; lihat AuthRepository.verifyOwnerPin.
    await _auth.verifyOwnerPin(ownerId: ownerId, pin: pin);

    await _db.transaction(() async {
      await _auth.requireOwner(ownerId);
      await _device.requireCashier('membatalkan transaksi');
      final summary = await _summaryOf(saleId).getSingleOrNull();
      if (summary == null) {
        throw const AppException('Transaksi tidak ditemukan.');
      }
      await _requireShiftAccess(actor, summary.shift);
      if (summary.isVoided) {
        throw const AppException('Transaksi ini sudah dibatalkan.');
      }
      if (!summary.isShiftOpen) {
        throw const AppException(
            'Shift transaksi ini sudah ditutup, jadi tidak bisa dibatalkan.');
      }

      final now = _now();
      final updated = await (_db.update(_db.sales)
            ..where((t) => t.id.equals(saleId) & t.status.equals('completed')))
          .write(SalesCompanion(
        status: const Value('voided'),
        voidReason: Value(cleanReason),
        voidedBy: Value(ownerId),
        voidedAt: Value(now),
      ));
      if (updated != 1) {
        throw const AppException('Transaksi ini tidak bisa dibatalkan.');
      }
      await _db.into(_db.auditLog).insert(AuditLogCompanion.insert(
            id: newId(),
            userId: Value(ownerId),
            action: 'void_sale',
            entity: 'sales',
            entityId: Value(saleId),
            detail: Value(jsonEncode({
              'actor_id': actor.id,
              'receipt_no': summary.sale.receiptNo,
              'total': summary.sale.total,
              'reason': cleanReason,
            })),
            createdAt: now,
          ));
    });
  }

  Selectable<SaleSummary> _summaryOf(String saleId) =>
      saleSummaries(_db, _db.sales.id.equals(saleId));

  /// Kasir hanya boleh membuka dan membatalkan transaksi shift miliknya.
  Future<void> _requireShiftAccess(User actor, Shift shift) async {
    final user = await _auth.requireActive(actor.id);
    if (!user.isOwner && shift.userId != user.id) {
      throw const AppException('Transaksi ini milik shift kasir lain.');
    }
  }

  Future<Receipt> _receiptFrom(SaleSummary? summary, User viewer) async {
    if (summary == null) throw const AppException('Transaksi tidak ditemukan.');
    await _requireShiftAccess(viewer, summary.shift);
    final items = await receiptItems(_db, _db.sales.id.equals(summary.sale.id));

    return Receipt(
      storeName: await _settings.storeName(),
      summary: summary,
      items: items[summary.sale.id] ?? const [],
    );
  }

  /// Memeriksa harga dan isi tiap baris, lalu mengembalikannya dengan nama
  /// terbaru dari database untuk disalin ke transaksi.
  Future<List<CartLine>> _verifiedLines(Cart cart) async {
    final products = {
      for (final p in await _db.select(_db.products).get()) p.id: p,
    };
    final flavors = {
      for (final f in await _db.select(_db.flavors).get()) f.id: f,
    };
    final bundleItems = await _db.select(_db.bundleItems).get();

    final verified = <CartLine>[];
    for (final line in cart.lines) {
      final product = products[line.productId];
      if (product == null || !product.isActive) {
        throw AppException(
            '${line.title} sudah tidak dijual. Hapus dari pesanan.');
      }
      if (product.price != line.unitPrice) {
        throw AppException(
            'Harga ${line.title} berubah. Hapus lalu tambahkan lagi.');
      }

      final counts = <String, int>{};
      final named = <CartFlavor>[];
      for (final f in line.flavors) {
        final flavor = flavors[f.flavorId];
        final single = products[f.productId];
        if (flavor == null ||
            single == null ||
            !flavor.isActive ||
            !single.isActive ||
            flavor.productId != f.productId) {
          throw AppException('Rasa ${f.name} tidak tersedia.');
        }
        if (f.qty <= 0) throw AppException('Jumlah ${f.name} tidak valid.');
        counts[f.productId] = (counts[f.productId] ?? 0) + f.qty;
        named.add(CartFlavor(
          flavorId: flavor.id,
          productId: single.id,
          name: flavorLabel(single.name, flavor.name),
          qty: f.qty,
        ));
      }

      final bool valid;
      if (product.kind == 'bundle') {
        final required = bundleItems.where((i) => i.bundleId == product.id);
        valid = line.isBundle &&
            required.length == counts.length &&
            required.every((i) => counts[i.productId] == i.qty);
      } else {
        valid = !line.isBundle &&
            line.flavors.length == 1 &&
            line.flavors.single.productId == product.id;
      }
      if (!valid) {
        throw AppException('Pilihan rasa ${line.title} belum sesuai isinya.');
      }
      verified.add(CartLine(
        id: line.id,
        productId: product.id,
        productName: product.name,
        unitPrice: product.price,
        isBundle: line.isBundle,
        flavors: named,
      ));
    }
    return verified;
  }

  Future<void> _validateStock(Cart cart, String date) async {
    final levels = await _stock.levels(date);
    final totals = cart.flavorTotals;
    for (final f in cart.lines.expand((l) => l.flavors)) {
      final available = levels[f.flavorId]?.available ?? 0;
      if (totals[f.flavorId]! > available) {
        throw AppException('Stok ${f.name} tinggal $available.');
      }
    }
  }

  /// Kode perangkat-tanggal-urutan. Transaksi tidak pernah dihapus, jadi
  /// jumlah transaksi + 1 tidak pernah terpakai ulang.
  Future<String> _nextReceiptNo(String deviceId, String date) async {
    final count = _db.sales.id.count();
    final query = _db.selectOnly(_db.sales)
      ..addColumns([count])
      ..where(_db.sales.deviceId.equals(deviceId) &
          _db.sales.businessDate.equals(date));
    final sequence = ((await query.getSingle()).read(count) ?? 0) + 1;
    final code = deviceId.substring(0, 3).toUpperCase();
    final day = date.replaceAll('-', '');
    return '$code-$day-${sequence.toString().padLeft(3, '0')}';
  }
}
