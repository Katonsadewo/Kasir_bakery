// Aturan stok dan tanda habis. Murni Dart supaya mudah dites.
import 'dart:math';

import '../core/app_exception.dart';
import 'cart.dart';
import 'flavor_shape.dart';

/// Isi cincin stok: bagian yang terisi (0 sampai 1), dan [total] untuk tulisan
/// "dari N pcs".
typedef StockRing = ({double fill, int total});

/// Satu stok: stok induk sebuah kategori (Donat, Bomboloni), atau stok milik
/// satu rasa di menu lain. Pergerakannya dari satu tanggal bisnis.
class StockLevel {
  const StockLevel({
    required this.stockItemId,
    required this.name,
    this.carried = 0,
    required this.produced,
    required this.sold,
    this.discarded = 0,
    this.adjusted = 0,
    this.flavorId,
    this.categoryId = '',
    this.categoryName = '',
    this.shape = FlavorShape.other,
    this.isRetired = false,
    this.onSale = true,
  });

  final String stockItemId;
  final String name;

  /// Sisa yang terbawa dari hari sebelumnya.
  final int carried;

  /// Setelah koreksi salah ketik.
  final int produced;
  final int sold;
  final int discarded;

  /// Jumlah selisih hasil hitung saat tutup shift.
  final int adjusted;

  /// Pemilik stok ini; null untuk stok induk yang dipakai satu kategori.
  final String? flavorId;
  final String categoryId;
  final String categoryName;

  /// Bentuk gambar kategorinya.
  final FlavorShape shape;

  /// Rasanya sudah pindah ke kategori yang punya stok induk, jadi stok ini
  /// tidak dipakai menjual lagi; sisanya hanya bisa dibuang atau dihitung.
  final bool isRetired;

  /// Ada menu yang dijual dari stok ini.
  final bool onSale;

  /// Sisa menurut aplikasi sebelum penyesuaian hasil hitung.
  int get expected => carried + produced - sold - discarded;

  /// Sisa sebenarnya, yang bisa dijual.
  int get available => expected + adjusted;

  /// Cincin stok: sisa dibagi (sisa kemarin + produksi - dibuang). [left] =
  /// sisa setelah dikurangi keranjang; tanpa itu memakai [available]. Bila hasil
  /// hitung membuat sisanya lebih banyak dari pembaginya, pembaginya menjadi
  /// sisa itu, supaya tidak tertulis "5 dari 3 pcs".
  StockRing ring({int? left}) {
    final total = max(available, carried + produced - discarded);
    return total <= 0
        ? (fill: 0, total: 0)
        : (fill: ((left ?? available) / total).clamp(0.0, 1.0), total: total);
  }

  /// Stok induk satu kategori, untuk bar atas layar kasir.
  bool get isShared => flavorId == null;

  /// Perlu tampil di layar stok. Yang tidak dijual lagi tampil selama bersisa
  /// atau baru bergerak hari ini.
  bool get isListed =>
      onSale ||
      available > 0 ||
      produced != 0 ||
      sold != 0 ||
      discarded != 0 ||
      adjusted != 0;
}

/// Kelompok stok di layar stok.
class StockSection {
  const StockSection({required this.title, required this.levels});

  /// Nama kategori; null untuk stok induk.
  final String? title;
  final List<StockLevel> levels;
}

/// Stok yang perlu tampil: stok induk dulu, menu lain per kategori, lalu sisa
/// stok lama rasa yang sudah pindah.
List<StockSection> stockSections(Iterable<StockLevel> levels) {
  final listed = levels.where((l) => l.isListed).toList();
  final shared = listed.where((l) => l.isShared).toList();
  final retired = listed.where((l) => l.isRetired).toList();
  final categories = <String, List<StockLevel>>{};
  for (final level in listed) {
    if (!level.isShared && !level.isRetired) {
      (categories[level.categoryId] ??= []).add(level);
    }
  }
  return [
    if (shared.isNotEmpty) StockSection(title: null, levels: shared),
    for (final levels in categories.values)
      StockSection(title: levels.first.categoryName, levels: levels),
    if (retired.isNotEmpty)
      StockSection(title: 'Sisa dari rasa yang sudah pindah', levels: retired),
  ];
}

/// Isi paket untuk satu jenis, beserta id semua rasa aktifnya.
typedef BundleItemInfo = ({
  String productId,
  String name,
  int qty,
  List<String> flavorIds,
});

/// Apa yang masih bisa dijual sekarang. Dipakai tampilan, keranjang, dan
/// checkout, supaya ketiganya memakai aturan yang sama.
class Availability {
  const Availability({
    required this.levels,
    required this.soldOut,
    required this.stockItemOf,
    this.inCart = const {},
  });

  /// Per id stok, dalam urutan tampil.
  final Map<String, StockLevel> levels;

  /// Id rasa yang ditandai habis.
  final Set<String> soldOut;

  /// Id rasa -> id stok yang dipakainya, termasuk yang berhenti dijual. Rasa
  /// yang tidak ada di peta tidak dikenal dan tidak bisa dijual.
  final Map<String, String> stockItemOf;

  /// Pcs per id stok yang sudah ada di keranjang; mengurangi [left].
  final Map<String, int> inCart;

  bool isSoldOut(String flavorId) => soldOut.contains(flavorId);

  /// Stok yang dipakai satu rasa, misal untuk menampilkan namanya.
  StockLevel? levelOf(String flavorId) => levels[stockItemOf[flavorId]];

  /// Stok induk untuk bar atas layar kasir; sisanya lewat [left].
  List<StockLevel> get sharedLevels =>
      [for (final l in levels.values) if (l.isShared && l.isListed) l];

  /// Sebelum dikurangi keranjang. Stok yang tidak dikenal dianggap 0.
  int _limit(String? stockItemId) => levels[stockItemId]?.available ?? 0;

  String _name(String? stockItemId) =>
      levels[stockItemId]?.name ?? 'tidak dikenal';

  /// Sisa satu stok setelah dikurangi isi keranjang, tidak pernah minus.
  int left(String? stockItemId) {
    final left = _limit(stockItemId) - (inCart[stockItemId] ?? 0);
    return left < 0 ? 0 : left;
  }

  /// Pcs yang masih bisa ditambah untuk satu rasa, tanpa melihat tanda habis.
  int leftFor(String flavorId) => left(stockItemOf[flavorId]);

  /// Alasan rasa ini tidak bisa ditambah ke pesanan; null bila bisa.
  String? flavorBlock(String flavorId) {
    if (isSoldOut(flavorId)) return 'Habis hari ini';
    if (leftFor(flavorId) > 0) return null;
    final id = stockItemOf[flavorId];
    // Nama stok milik rasa sama dengan nama rasanya, jadi tidak perlu diulang.
    final own = levelOf(flavorId)?.isShared == false;
    if (_limit(id) <= 0) return own ? 'Stok habis' : 'Stok ${_name(id)} habis';
    return own
        ? 'Semua sudah di pesanan'
        : 'Semua ${_name(id)} sudah di pesanan';
  }

  /// Alasan paket ini tidak bisa dipilih; null bila bisa.
  String? bundleBlock(List<BundleItemInfo> items) {
    final reasons = <String>[];
    final needs = <String?, int>{};
    final soldOutItems = <String>[];
    for (final item in items) {
      if (item.flavorIds.every(isSoldOut)) {
        soldOutItems.add('Semua rasa ${item.name} habis');
      }
      final ids = {for (final id in item.flavorIds) stockItemOf[id]};
      if (ids.length == 1) {
        // Bisa dipakai bersama jenis lain, jadi dijumlahkan dulu.
        needs[ids.single] = (needs[ids.single] ?? 0) + item.qty;
      } else {
        final usable = {
          for (final id in item.flavorIds)
            if (!isSoldOut(id)) stockItemOf[id],
        };
        final total = usable.fold(0, (sum, id) => sum + left(id));
        if (usable.isNotEmpty && total < item.qty) {
          reasons.add(
              'Stok ${item.name} tinggal $total, perlu ${item.qty}');
        }
      }
    }
    for (final MapEntry(key: id, value: need) in needs.entries) {
      if (left(id) < need) {
        reasons.add('Stok ${_name(id)} tinggal ${left(id)}, perlu $need');
      }
    }
    reasons.addAll(soldOutItems);
    return reasons.isEmpty ? null : reasons.join('. ');
  }

  /// Masalah stok dan tanda habis yang membuat [cart] tidak bisa dibayar.
  /// Aturan lengkapnya di cartProblems.
  List<String> problemsOf(Cart cart) {
    final flavors = {
      for (final f in cart.lines.expand((l) => l.flavors)) f.flavorId: f,
    };
    return [
      for (final MapEntry(key: id, value: total)
          in cart.stockTotals(stockItemOf).entries)
        if (total > _limit(id))
          'Stok ${_name(id)} tinggal ${_limit(id)}, '
              'pesanan ini butuh $total.',
      for (final f in flavors.values)
        if (!stockItemOf.containsKey(f.flavorId))
          'Rasa ${f.name} tidak tersedia.'
        else if (isSoldOut(f.flavorId))
          '${f.name} ditandai habis hari ini. Hapus dari pesanan.',
    ];
  }

  /// Menolak perubahan keranjang dari [before] ke [after] yang menambah pcs
  /// melebihi stok atau menambah rasa yang habis. Pengurangan selalu boleh,
  /// juga bila keranjangnya masih melebihi stok (misal draf kemarin).
  void checkAdded(Cart before, Cart after) {
    final flavorsBefore = before.flavorTotals;
    final flavorsAfter = after.flavorTotals;
    for (final f in after.lines.expand((l) => l.flavors)) {
      if (flavorsAfter[f.flavorId]! <= (flavorsBefore[f.flavorId] ?? 0)) {
        continue;
      }
      if (!stockItemOf.containsKey(f.flavorId)) {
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
      final limit = _limit(id);
      if (total <= had || total <= limit) continue;
      final name = _name(id);
      if (limit <= 0) throw AppException('Stok $name habis.');
      throw AppException(had == 0
          ? 'Stok $name tinggal $limit.'
          : 'Stok $name tinggal $limit, sudah $had di pesanan.');
    }
  }
}
