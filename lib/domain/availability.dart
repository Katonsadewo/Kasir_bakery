// Aturan stok induk dan tanda habis. Murni Dart supaya mudah dites.
import '../core/app_exception.dart';
import 'cart.dart';

/// Satu stok induk (Donat atau Bomboloni) pada satu tanggal bisnis.
class StockLevel {
  const StockLevel({
    required this.stockItemId,
    required this.name,
    required this.produced,
    required this.sold,
  });

  final String stockItemId;
  final String name;

  /// Setelah koreksi.
  final int produced;
  final int sold;

  int get available => produced - sold;
}

/// Isi paket untuk satu jenis, beserta id semua rasa aktifnya.
typedef BundleItemInfo = ({
  String productId,
  String name,
  int qty,
  List<String> flavorIds,
});

/// Apa yang masih bisa dijual pada satu hari. Dipakai tampilan, keranjang, dan
/// checkout, supaya ketiganya memakai aturan yang sama.
class Availability {
  const Availability({
    required this.levels,
    required this.soldOut,
    required this.stockItemOf,
    this.inCart = const {},
  });

  /// Per id stok induk, dalam urutan tampil.
  final Map<String, StockLevel> levels;

  /// Id rasa yang ditandai habis.
  final Set<String> soldOut;

  /// Id jenis satuan -> id stok induknya, termasuk jenis nonaktif.
  final Map<String, String> stockItemOf;

  /// Pcs per stok induk yang sudah ada di keranjang; mengurangi [left].
  final Map<String, int> inCart;

  bool isSoldOut(String flavorId) => soldOut.contains(flavorId);

  /// Sisa satu stok induk setelah dikurangi isi keranjang, tidak pernah minus.
  int left(String stockItemId) {
    final left =
        (levels[stockItemId]?.available ?? 0) - (inCart[stockItemId] ?? 0);
    return left < 0 ? 0 : left;
  }

  /// Sisa stok induk milik satu jenis satuan.
  int leftFor(String productId) => left(stockItemOf[productId] ?? '');

  /// Alasan rasa ini tidak bisa ditambah ke pesanan; null bila bisa.
  String? flavorBlock({required String productId, required String flavorId}) {
    if (isSoldOut(flavorId)) return 'Habis hari ini';
    if (leftFor(productId) > 0) return null;
    final level = levels[stockItemOf[productId]];
    if (level == null || level.available <= 0) {
      return 'Stok ${level?.name ?? 'tidak dikenal'} habis';
    }
    return 'Semua ${level.name} sudah di pesanan';
  }

  /// Alasan paket ini tidak bisa dipilih; null bila bisa.
  String? bundleBlock(List<BundleItemInfo> items) {
    final needs = <String, int>{};
    for (final item in items) {
      final id = stockItemOf[item.productId] ?? '';
      needs[id] = (needs[id] ?? 0) + item.qty;
    }
    final reasons = [
      for (final MapEntry(key: id, value: need) in needs.entries)
        if (left(id) < need)
          'Stok ${levels[id]?.name ?? 'tidak dikenal'} tinggal ${left(id)}, '
              'perlu $need',
      for (final item in items)
        if (item.flavorIds.every(isSoldOut)) 'Semua rasa ${item.name} habis',
    ];
    return reasons.isEmpty ? null : reasons.join('. ');
  }

  /// Yang membuat checkout [cart] pasti ditolak, misal draf dari kemarin.
  /// Kosong bila semuanya bisa dijual.
  List<String> problemsOf(Cart cart) {
    final totals = cart.stockTotals(stockItemOf);
    final flavors = {
      for (final f in cart.lines.expand((l) => l.flavors)) f.flavorId: f,
    };
    return [
      for (final MapEntry(key: id, value: total) in totals.entries)
        if (total > (levels[id]?.available ?? 0))
          'Stok ${levels[id]?.name ?? 'tidak dikenal'} tinggal '
              '${levels[id]?.available ?? 0}, pesanan ini butuh $total.',
      for (final f in flavors.values)
        if (!stockItemOf.containsKey(f.productId))
          'Rasa ${f.name} tidak tersedia.'
        else if (isSoldOut(f.flavorId))
          '${f.name} ditandai habis hari ini. Hapus dari pesanan.',
    ];
  }

  /// Menolak perubahan keranjang dari [before] ke [after] yang menambah pcs
  /// melebihi stok induk atau menambah rasa yang habis. Pengurangan selalu
  /// boleh, juga bila keranjangnya masih melebihi stok (misal draf kemarin).
  void checkAdded(Cart before, Cart after) {
    final flavorsBefore = before.flavorTotals;
    final flavorsAfter = after.flavorTotals;
    for (final f in after.lines.expand((l) => l.flavors)) {
      if (flavorsAfter[f.flavorId]! <= (flavorsBefore[f.flavorId] ?? 0)) {
        continue;
      }
      if (!stockItemOf.containsKey(f.productId)) {
        throw AppException('Rasa ${f.name} tidak tersedia.');
      }
      if (isSoldOut(f.flavorId)) {
        throw AppException('${f.name} ditandai habis hari ini.');
      }
    }

    final totalsBefore = before.stockTotals(stockItemOf);
    for (final MapEntry(key: id, value: total)
        in after.stockTotals(stockItemOf).entries) {
      final had = totalsBefore[id] ?? 0;
      final available = levels[id]?.available ?? 0;
      if (total <= had || total <= available) continue;
      final name = levels[id]?.name ?? 'tidak dikenal';
      if (available <= 0) throw AppException('Stok $name habis.');
      throw AppException(had == 0
          ? 'Stok $name tinggal $available.'
          : 'Stok $name tinggal $available, sudah $had di pesanan.');
    }
  }
}
