import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/app_exception.dart';
import '../core/ids.dart';
import '../core/time.dart';
import '../domain/cart.dart';
import 'app_database.dart';
import 'providers.dart';

/// Pesanan yang sedang disusun. Tidak terikat pada pengguna yang login, jadi
/// tetap ada saat aplikasi terkunci.
final cartProvider =
    AsyncNotifierProvider<CartNotifier, Cart>(CartNotifier.new);

/// Semua perubahan dikerjakan berurutan dan drafnya disimpan sebelum tampil.
/// Bila ditolak (misal stok kurang) metode melempar [AppException] dan
/// keranjang tidak berubah sama sekali.
class CartNotifier extends AsyncNotifier<Cart> {
  Future<void> _queue = Future.value();
  Future<String>? _checkout;

  @override
  Future<Cart> build() async =>
      await ref.watch(settingsRepositoryProvider).cartDraft() ??
      Cart(id: newId());

  /// Menambah satuan; digabung dengan baris rasa yang sama.
  Future<void> addSingle(Product product, Flavor flavor, {int qty = 1}) {
    return _change((cart) {
      if (qty <= 0) throw const AppException('Jumlah harus lebih dari 0.');
      final current = cart.singleLineOf(flavor.id)?.qty ?? 0;
      return _withSingle(cart, product, flavor, current + qty);
    });
  }

  /// Menyetel jumlah satuan satu rasa. 0 menghapusnya.
  Future<void> setSingleQty(Product product, Flavor flavor, int qty) =>
      _change((cart) => _withSingle(cart, product, flavor, qty));

  /// Menambah atau mengurangi jumlah baris satuan sebesar [delta].
  Future<void> changeLineQty(String lineId, int delta) => _change((cart) {
        final line = cart.lineById(lineId);
        return line == null ? cart : cart.setQty(lineId, line.qty + delta);
      });

  /// Menyetel jumlah baris satuan. 0 menghapusnya.
  Future<void> setLineQty(String lineId, int qty) =>
      _change((cart) => cart.setQty(lineId, qty));

  /// Menyimpan paket sebagai baris baru, atau mengganti isi baris [lineId].
  Future<void> saveBundle(
    Product bundle,
    BundleSelection selection, {
    String? lineId,
  }) {
    return _change((cart) {
      if (!selection.isComplete) {
        throw AppException('Pilihan rasa ${bundle.name} belum sesuai isinya.');
      }
      return cart.put(CartLine(
        id: lineId ?? newId(),
        productId: bundle.id,
        productName: bundle.name,
        unitPrice: bundle.price,
        isBundle: true,
        flavors: selection.flavors,
      ));
    });
  }

  Future<void> removeLine(String lineId) =>
      _change((cart) => cart.remove(lineId));

  Future<void> setNote(String note) => _change((cart) => cart.withNote(note));

  Future<void> clear() => _change((_) => Cart(id: newId()));

  /// Menyimpan transaksi atas nama pengguna yang login, mengosongkan
  /// keranjang, dan mengembalikan id transaksi. Panggilan kedua selagi yang
  /// pertama berjalan mendapat hasil yang sama.
  Future<String> checkout(PaymentInput payment) =>
      _checkout ??= _runCheckout(payment);

  /// Selesai setelah semua perubahan yang sudah diminta tersimpan.
  Future<void> settled() => _queue;

  Future<String> _runCheckout(PaymentInput payment) async {
    final cashier = ref.read(sessionProvider);
    try {
      return await _enqueue(() async {
        if (cashier == null) throw const AppException('Masuk dengan PIN dulu.');
        final saleId = await ref.read(salesRepositoryProvider).checkout(
              cashier: cashier,
              cart: await future,
              payment: payment,
            );
        state = AsyncData(Cart(id: newId()));
        return saleId;
      });
    } finally {
      _checkout = null;
    }
  }

  Future<void> _change(Cart Function(Cart cart) update) {
    return _enqueue(() async {
      final current = await future;
      var next = update(current);
      // Catatan pesanan yang dikosongkan jangan terbawa ke pembeli berikutnya.
      if (next.isEmpty && !current.isEmpty) next = Cart(id: newId());
      await _checkStock(current, next);
      await ref.read(settingsRepositoryProvider).saveCartDraft(next);
      state = AsyncData(next);
    });
  }

  /// Hanya menolak rasa yang bertambah, supaya draf yang melebihi stok (misal
  /// dari kemarin) tetap bisa dikurangi sedikit demi sedikit.
  Future<void> _checkStock(Cart current, Cart next) async {
    final before = current.flavorTotals;
    final after = next.flavorTotals;
    final added = next.lines.expand((l) => l.flavors).where(
        (f) => after[f.flavorId]! > (before[f.flavorId] ?? 0)).toList();
    if (added.isEmpty) return;

    final today = businessDateOf(ref.read(clockProvider)());
    final levels = await ref.read(stockRepositoryProvider).levels(today);
    for (final f in added) {
      final available = levels[f.flavorId]?.available ?? 0;
      if (after[f.flavorId]! <= available) continue;
      if (available <= 0) throw AppException('Stok ${f.name} habis.');
      final inCart = before[f.flavorId] ?? 0;
      throw AppException(inCart == 0
          ? 'Stok ${f.name} tinggal $available.'
          : 'Stok ${f.name} tinggal $available, sudah $inCart di pesanan.');
    }
  }

  Cart _withSingle(Cart cart, Product product, Flavor flavor, int qty) {
    final line = cart.singleLineOf(flavor.id);
    if (line != null) return cart.setQty(line.id, qty);
    if (qty <= 0) return cart;
    return cart.put(CartLine(
      id: newId(),
      productId: product.id,
      productName: product.name,
      unitPrice: product.price,
      isBundle: false,
      flavors: [
        CartFlavor(
          flavorId: flavor.id,
          productId: product.id,
          name: flavorLabel(product.name, flavor.name),
          qty: qty,
        ),
      ],
    ));
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }
}

/// Sisa yang masih bisa ditambahkan per id rasa: stok hari ini dikurangi isi
/// keranjang, tidak pernah minus. Rasa yang tidak ada di peta = 0. Isi
/// parameter dengan id baris paket yang sedang diedit supaya isinya sendiri
/// tidak ikut mengurangi; selain itu null.
final remainingStockProvider =
    Provider.autoDispose.family<Map<String, int>, String?>((ref, exceptLineId) {
  final stock = ref.watch(todayStockProvider).valueOrNull;
  final cart = ref.watch(cartProvider).valueOrNull;
  if (stock == null || cart == null) return const {};
  return stock.map((flavorId, level) {
    final left =
        level.available - cart.qtyOf(flavorId, exceptLineId: exceptLineId);
    return MapEntry(flavorId, left < 0 ? 0 : left);
  });
});

typedef OverStockFlavor = ({
  String flavorId,
  String name,
  int inCart,
  int available,
});

/// Rasa di keranjang yang melebihi stok hari ini, misal draf dari kemarin.
/// Pembayaran pasti ditolak selama daftar ini berisi.
final overStockProvider = Provider.autoDispose<List<OverStockFlavor>>((ref) {
  final stock = ref.watch(todayStockProvider).valueOrNull;
  final cart = ref.watch(cartProvider).valueOrNull;
  if (stock == null || cart == null) return const [];
  final names = {
    for (final f in cart.lines.expand((l) => l.flavors)) f.flavorId: f.name,
  };
  return [
    for (final MapEntry(key: flavorId, value: inCart)
        in cart.flavorTotals.entries)
      if (inCart > (stock[flavorId]?.available ?? 0))
        (
          flavorId: flavorId,
          name: names[flavorId]!,
          inCart: inCart,
          available: stock[flavorId]?.available ?? 0,
        ),
  ];
});
