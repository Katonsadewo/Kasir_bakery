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

/// Paling banyak pcs satu sub kategori tanpa hitungan stok dalam satu pesanan,
/// untuk menangkap salah ketik.
const maxUntrackedPcs = 999;

/// Jatah yang dipakai bersama: id stok induk, atau id sub kategori itu sendiri
/// bila tanpa hitungan stok. Null bila sub kategorinya tidak dikenal.
String? stockPoolOf(Map<String, String?> stockItemOf, String productId) =>
    stockItemOf.containsKey(productId)
        ? stockItemOf[productId] ?? productId
        : null;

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

  /// Id sub kategori -> id stok induknya, termasuk yang berhenti dijual. Null
  /// berarti tanpa hitungan stok; tidak ada di peta berarti tidak dikenal dan
  /// tidak bisa dijual.
  final Map<String, String?> stockItemOf;

  /// Pcs per [stockPoolOf] yang sudah ada di keranjang; mengurangi [left].
  final Map<String, int> inCart;

  bool isSoldOut(String flavorId) => soldOut.contains(flavorId);

  /// Apakah sub kategori ini punya stok induk yang dihitung.
  bool tracksStock(String productId) => stockItemOf[productId] != null;

  String? poolOf(String productId) => stockPoolOf(stockItemOf, productId);

  /// Batas satu jatah sebelum dikurangi keranjang. Stok induk yang tidak
  /// dikenal dianggap 0, bukan tanpa batas.
  int _limit(String? pool) {
    if (_isUntracked(pool)) return maxUntrackedPcs;
    return levels[pool]?.available ?? 0;
  }

  bool _isUntracked(String? pool) =>
      stockItemOf.containsKey(pool) && stockItemOf[pool] == null;

  String _stockName(String? pool) => levels[pool]?.name ?? 'tidak dikenal';

  /// Sisa satu stok induk setelah dikurangi isi keranjang, tidak pernah minus.
  int left(String stockItemId) => _left(stockItemId);

  int _left(String? pool) {
    final left = _limit(pool) - (inCart[pool] ?? 0);
    return left < 0 ? 0 : left;
  }

  /// Pcs yang masih bisa ditambah untuk satu sub kategori. Tanpa hitungan
  /// stok, batasnya [maxUntrackedPcs].
  int leftFor(String productId) => _left(poolOf(productId));

  /// Alasan rasa ini tidak bisa ditambah ke pesanan; null bila bisa.
  String? flavorBlock({required String productId, required String flavorId}) {
    if (isSoldOut(flavorId)) return 'Habis hari ini';
    if (leftFor(productId) > 0) return null;
    final pool = poolOf(productId);
    if (_limit(pool) <= 0) return 'Stok ${_stockName(pool)} habis';
    return _isUntracked(pool)
        ? 'Sudah $maxUntrackedPcs pcs di pesanan'
        : 'Semua ${_stockName(pool)} sudah di pesanan';
  }

  /// Alasan paket ini tidak bisa dipilih; null bila bisa.
  String? bundleBlock(List<BundleItemInfo> items) {
    final needs = <String?, int>{};
    for (final item in items) {
      final pool = poolOf(item.productId);
      needs[pool] = (needs[pool] ?? 0) + item.qty;
    }
    final reasons = [
      for (final MapEntry(key: pool, value: need) in needs.entries)
        if (_left(pool) < need)
          _isUntracked(pool)
              ? 'Pesanan sudah terlalu banyak'
              : 'Stok ${_stockName(pool)} tinggal ${_left(pool)}, perlu $need',
      for (final item in items)
        if (item.flavorIds.every(isSoldOut)) 'Semua rasa ${item.name} habis',
    ];
    return reasons.isEmpty ? null : reasons.join('. ');
  }

  /// Masalah stok dan tanda habis yang membuat [cart] tidak bisa dibayar.
  /// Aturan lengkapnya di cartProblems.
  List<String> problemsOf(Cart cart) {
    final flavors = {
      for (final f in cart.lines.expand((l) => l.flavors)) f.flavorId: f,
    };
    return [
      for (final MapEntry(key: pool, value: total)
          in cart.stockTotals(stockItemOf).entries)
        if (total > _limit(pool))
          _isUntracked(pool)
              ? _tooMany(cart, pool)
              : 'Stok ${_stockName(pool)} tinggal ${_limit(pool)}, '
                  'pesanan ini butuh $total.',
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
    for (final MapEntry(key: pool, value: total)
        in after.stockTotals(stockItemOf).entries) {
      final had = totalsBefore[pool] ?? 0;
      final limit = _limit(pool);
      if (total <= had || total <= limit) continue;
      if (_isUntracked(pool)) throw AppException(_tooMany(after, pool));
      final name = _stockName(pool);
      if (limit <= 0) throw AppException('Stok $name habis.');
      throw AppException(had == 0
          ? 'Stok $name tinggal $limit.'
          : 'Stok $name tinggal $limit, sudah $had di pesanan.');
    }
  }

  /// [productId] = sub kategori tanpa hitungan stok.
  String _tooMany(Cart cart, String productId) {
    final names = {
      for (final f in cart.lines.expand((l) => l.flavors))
        if (f.productId == productId) f.name,
    };
    return '${names.join(' dan ')} paling banyak $maxUntrackedPcs pcs '
        'dalam satu pesanan.';
  }
}
