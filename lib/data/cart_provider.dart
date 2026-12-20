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
  Future<void> addSingle(SingleWithFlavors single, Flavor flavor,
      {int qty = 1}) {
    return _change((cart) {
      if (qty <= 0) throw const AppException('Jumlah harus lebih dari 0.');
      final current = cart.singleLineOf(flavor.id)?.qty ?? 0;
      return _withSingle(cart, single, flavor, current + qty);
    });
  }

  /// Menyetel jumlah satuan satu rasa. 0 menghapusnya.
  Future<void> setSingleQty(SingleWithFlavors single, Flavor flavor, int qty) =>
      _change((cart) => _withSingle(cart, single, flavor, qty));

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
        unitPrice: bundle.price!,
        isBundle: true,
        flavors: selection.flavors,
      ));
    });
  }

  Future<void> removeLine(String lineId) =>
      _change((cart) => cart.remove(lineId));

  Future<void> setNote(String note) => _change((cart) => cart.withNote(note));

  /// Memperbarui nama, harga, dan sub kategori semua baris ke menu sekarang;
  /// pilihan dan jumlahnya tetap. Barang yang tidak dijual lagi harus dihapus
  /// sendiri, dan isi paket yang rasanya pindah harus diganti sendiri.
  Future<void> updateToMenu() async {
    final menu = (await ref.read(menuRepositoryProvider).load()).catalog;
    await _change(menu.updated);
  }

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

  /// Aturannya di [Availability.checkAdded]. Pengurangan tidak membaca stok.
  Future<void> _checkStock(Cart current, Cart next) async {
    final before = current.flavorTotals;
    final after = next.flavorTotals;
    if (after.entries.every((e) => e.value <= (before[e.key] ?? 0))) return;

    final today = businessDateOf(ref.read(clockProvider)());
    (await ref.read(stockRepositoryProvider).availability(today))
        .checkAdded(current, next);
  }

  Cart _withSingle(
      Cart cart, SingleWithFlavors single, Flavor flavor, int qty) {
    final line = cart.singleLineOf(flavor.id);
    if (line != null) return cart.setQty(line.id, qty);
    if (qty <= 0) return cart;
    return cart.put(CartLine(
      id: newId(),
      productId: single.product.id,
      productName: single.fullName,
      unitPrice: flavor.price,
      isBundle: false,
      flavors: [
        CartFlavor(
          flavorId: flavor.id,
          productId: single.product.id,
          name: single.labelOf(flavor),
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

/// Apa yang masih bisa dijual hari ini, sudah dikurangi isi keranjang; null
/// selama datanya dimuat. Isi parameter dengan id baris paket yang sedang
/// diedit supaya isinya sendiri tidak ikut mengurangi; selain itu null.
final availabilityProvider =
    Provider.autoDispose.family<Availability?, String?>((ref, exceptLineId) {
  final levels = ref.watch(todayStockProvider).valueOrNull;
  final soldOut = ref.watch(soldOutFlavorsProvider).valueOrNull;
  final menu = ref.watch(fullMenuProvider).valueOrNull?.catalog;
  final cart = ref.watch(cartProvider).valueOrNull;
  if (levels == null || soldOut == null || menu == null || cart == null) {
    return null;
  }
  return Availability(
    levels: levels,
    soldOut: soldOut,
    stockItemOf: menu.stockItemOf,
    inCart: cart.stockTotals(menu.stockItemOf, exceptLineId: exceptLineId),
  );
});

/// Pesan siap tampil tentang isi keranjang: melebihi stok induk, ditandai
/// habis, harga lama, pindah sub kategori, atau berhenti dijual. Aturannya sama dengan checkout,
/// jadi pembayaran pasti ditolak selama daftar ini berisi.
final cartProblemsProvider = Provider.autoDispose<List<String>>((ref) {
  final stock = ref.watch(availabilityProvider(null));
  final menu = ref.watch(fullMenuProvider).valueOrNull?.catalog;
  final cart = ref.watch(cartProvider).valueOrNull;
  if (stock == null || menu == null || cart == null) return const [];
  return cartProblems(cart, menu, stock);
});

/// Ada harga lama atau rasa pindahan di keranjang; tawarkan
/// [CartNotifier.updateToMenu].
final cartOutdatedProvider = Provider.autoDispose<bool>((ref) {
  final menu = ref.watch(fullMenuProvider).valueOrNull?.catalog;
  final cart = ref.watch(cartProvider).valueOrNull;
  return menu != null && cart != null && menu.isOutdated(cart);
});
