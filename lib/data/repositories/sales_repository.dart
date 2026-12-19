import 'package:drift/drift.dart';

import '../../core/app_exception.dart';
import '../../core/ids.dart';
import '../../core/time.dart';
import '../../domain/cart.dart';
import '../app_database.dart';
import 'settings_repository.dart';
import 'stock_repository.dart';

class ReceiptItem {
  const ReceiptItem(this.item, this.flavors, {required this.isBundle});

  final SaleItem item;
  final List<SaleItemFlavor> flavors;
  final bool isBundle;
}

class Receipt {
  const Receipt({
    required this.storeName,
    required this.sale,
    required this.cashierName,
    required this.items,
    required this.payment,
  });

  final String storeName;
  final Sale sale;
  final String cashierName;
  final List<ReceiptItem> items;
  final Payment payment;
}

class SalesRepository {
  SalesRepository(this._db, {int Function() clock = nowMs})
      : _now = clock,
        _stock = StockRepository(_db, clock: clock),
        _settings = SettingsRepository(_db);

  final AppDatabase _db;
  final int Function() _now;
  final StockRepository _stock;
  final SettingsRepository _settings;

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

  Future<Receipt> receiptOf(String saleId) async {
    final sale = await (_db.select(_db.sales)
          ..where((t) => t.id.equals(saleId)))
        .getSingleOrNull();
    if (sale == null) throw const AppException('Transaksi tidak ditemukan.');
    final cashier = await (_db.select(_db.users)
          ..where((t) => t.id.equals(sale.cashierId)))
        .getSingle();
    final payment = await (_db.select(_db.payments)
          ..where((t) => t.saleId.equals(saleId)))
        .getSingle();
    final items = await (_db.select(_db.saleItems)
          ..where((t) => t.saleId.equals(saleId))
          ..orderBy([(t) => OrderingTerm.asc(t.rowId)]))
        .get();
    final flavors = await (_db.select(_db.saleItemFlavors)
          ..where((t) => t.saleItemId.isIn(items.map((i) => i.id)))
          ..orderBy([(t) => OrderingTerm.asc(t.rowId)]))
        .get();
    final bundles = await (_db.select(_db.products)
          ..where((t) => t.kind.equals('bundle')))
        .get();
    final bundleIds = {for (final b in bundles) b.id};

    return Receipt(
      storeName: await _settings.storeName(),
      sale: sale,
      cashierName: cashier.name,
      payment: payment,
      items: [
        for (final item in items)
          ReceiptItem(
            item,
            flavors.where((f) => f.saleItemId == item.id).toList(),
            isBundle: bundleIds.contains(item.productId),
          ),
      ],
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
