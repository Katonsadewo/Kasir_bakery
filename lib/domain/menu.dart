// Aturan menu dan harga. Murni Dart supaya mudah dites.
import '../core/app_exception.dart';
import '../core/format.dart';
import 'availability.dart';
import 'cart.dart';

/// Batas atas harga, untuk menangkap salah ketik.
const maxPrice = 10000000;

/// Panjang nama kategori, sub kategori, dan rasa yang diketik owner.
const maxNameLength = 40;

/// Warna gambar rasa yang bisa dipilih (ARGB). Yang sudah terpakai di database
/// jangan diubah atau dihapus.
const flavorPalette = <({String name, int argb})>[
  (name: 'Putih', argb: 0xFFF7F2E8),
  (name: 'Krem', argb: 0xFFF3DDB3),
  (name: 'Kuning muda', argb: 0xFFF8E08E),
  (name: 'Kuning', argb: 0xFFF2B93B),
  (name: 'Oranye', argb: 0xFFE8843C),
  (name: 'Merah', argb: 0xFFD64545),
  (name: 'Merah muda', argb: 0xFFF29BB2),
  (name: 'Ungu', argb: 0xFF9A77C7),
  (name: 'Biru', argb: 0xFF5B9BD5),
  (name: 'Hijau mint', argb: 0xFF8FD3B6),
  (name: 'Hijau', argb: 0xFF8DB255),
  (name: 'Hijau tua', argb: 0xFF4F7F4B),
  (name: 'Karamel', argb: 0xFFC68642),
  (name: 'Coklat', argb: 0xFF7B4A2E),
  (name: 'Coklat tua', argb: 0xFF4A2C1D),
  (name: 'Hitam', argb: 0xFF2B2B2B),
];

/// Warna rasa yang belum dipilihkan warnanya: Karamel.
const defaultFlavorColor = 0xFFC68642;

/// Nama yang diketik: tanpa spasi di ujung dan tanpa spasi ganda.
String cleanName(String name) => name.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Untuk membandingkan nama kembar, tanpa beda huruf besar dan kecil.
String nameKey(String name) => cleanName(name).toLowerCase();

/// [cleanName], atau melempar bila kosong atau terlalu panjang.
String checkName(String name) {
  final clean = cleanName(name);
  if (clean.isEmpty) throw const AppException('Nama wajib diisi.');
  if (clean.length > maxNameLength) {
    throw const AppException('Nama paling panjang $maxNameLength huruf.');
  }
  return clean;
}

void checkPrice(int price) {
  if (price <= 0) throw const AppException('Harga harus lebih dari 0.');
  if (price > maxPrice) {
    throw AppException('Harga paling banyak ${formatRupiah(maxPrice)}.');
  }
}

/// Menaruh [prefix] di depan [name], kecuali [name] sudah sama atau sudah
/// diawali dengannya, supaya tidak menjadi "Saltbread Saltbread Keju".
String _prefixed(String prefix, String name) =>
    '${nameKey(name)} '.startsWith('${nameKey(prefix)} ')
        ? name
        : '$prefix $name';

/// Nama lengkap sub kategori di struk dan laporan: "Donat" + "Topping" ->
/// "Donat Topping". Sub kategori yang bernama sama dengan kategorinya tidak
/// digandakan.
String subcategoryFullName(
        {required String category, required String subcategory}) =>
    _prefixed(category, subcategory);

/// Nama lengkap rasa di keranjang, struk, dan laporan, karena nama rasa bisa
/// kembar. Kategori dengan tab terpisah tidak menyebut nama kategorinya:
/// "Topping Oreo", tapi "Bomboloni Classic Vanila".
String flavorLabel({
  required String category,
  required bool separateTabs,
  required String subcategory,
  required String flavor,
}) {
  final label = _prefixed(subcategory, flavor);
  return separateTabs ? label : _prefixed(category, label);
}

/// Harga paket dibanding membeli isinya satuan dengan rasa termurah.
enum BundleDeal { cheaper, same, pricier }

/// Total harga isi paket bila semua rasanya yang termurah atau termahal.
typedef SinglesTotal = ({int min, int max});

class BundlePriceCheck {
  const BundlePriceCheck({required this.price, required this.singles});

  final int price;

  /// Dari harga rasa yang masih dijual sekarang. Null bila ada isi paket tanpa
  /// rasa aktif, jadi tidak ada pembandingnya (paketnya juga tidak tampil).
  final SinglesTotal? singles;

  BundleDeal? get deal => switch (singles) {
        null => null,
        (:final min, max: _) when price < min => BundleDeal.cheaper,
        (:final min, max: _) when price == min => BundleDeal.same,
        _ => BundleDeal.pricier,
      };

  /// Boleh disimpan, tapi perlu diberi peringatan.
  bool get isWarning => deal == BundleDeal.pricier;

  /// Siap tampil: "Beli satuan Rp 45.000", atau "Beli satuan Rp 45.000 sampai
  /// Rp 51.000" bila harga rasanya berbeda.
  String get singlesLabel => switch (singles) {
        null => 'Belum ada pembanding: ada isi paket tanpa rasa yang dijual',
        (:final min, :final max) when min == max =>
          'Beli satuan ${formatRupiah(min)}',
        (:final min, :final max) =>
          'Beli satuan ${formatRupiah(min)} sampai ${formatRupiah(max)}',
      };

  /// Siap tampil, misal "Hemat Rp 5.000"; null tanpa pembanding. Selisihnya
  /// terhadap rasa termurah, dan disebut bila harga rasanya berbeda.
  String? get label {
    final singles = this.singles;
    if (singles == null) return null;
    final difference = formatRupiah((price - singles.min).abs());
    final ranged = singles.min != singles.max;
    final from = ranged ? ' dari rasa termurah' : '';
    return switch (deal!) {
      BundleDeal.cheaper => 'Hemat $difference$from',
      BundleDeal.same => ranged
          ? 'Sama dengan beli satuan rasa termurah'
          : 'Sama dengan beli satuan',
      BundleDeal.pricier => 'Lebih mahal $difference$from',
    };
  }
}

/// Sub kategori atau paket seperti di database sekarang.
class CatalogProduct {
  const CatalogProduct({
    required this.id,
    required this.name,
    this.price,
    required this.isBundle,
    required this.onSale,
    this.needs = const {},
  });

  final String id;

  /// Nama lengkap, misal "Donat Topping".
  final String name;

  /// Hanya paket; null untuk sub kategori karena harganya per rasa.
  final int? price;
  final bool isBundle;

  /// Termasuk status kategorinya, atau status semua isi paketnya.
  final bool onSale;

  /// Isi paket: id sub kategori -> pcs.
  final Map<String, int> needs;
}

class CatalogFlavor {
  const CatalogFlavor({
    required this.id,
    required this.productId,
    required this.label,
    required this.price,
    required this.onSale,
  });

  final String id;

  /// Sub kategorinya sekarang.
  final String productId;

  /// Lihat [flavorLabel].
  final String label;

  /// Harga satuan per pcs.
  final int price;

  /// Rasa, sub kategori, dan kategorinya semua aktif.
  final bool onSale;
}

/// Semua menu, termasuk yang berhenti dijual, untuk memeriksa keranjang.
/// Dipakai layar kasir dan checkout supaya aturannya sama.
class MenuCatalog {
  const MenuCatalog({
    required this.products,
    required this.flavors,
    required this.stockItemOf,
  });

  /// Per id, dalam urutan tampil.
  final Map<String, CatalogProduct> products;
  final Map<String, CatalogFlavor> flavors;

  /// Lihat [Availability.stockItemOf].
  final Map<String, String?> stockItemOf;

  /// Yang membuat [cart] tidak bisa dibayar: harga lama, rasa yang pindah sub
  /// kategori, berhenti dijual, atau isi paket yang salah. Ganti nama saja
  /// tidak menghalangi.
  List<String> problemsOf(Cart cart) =>
      {for (final line in cart.lines) ..._problemsOf(line)}.toList();

  /// Ada harga lama atau rasa pindahan yang bisa diperbaiki dengan [updated].
  bool isOutdated(Cart cart) => cart.lines.any((line) {
        if (line.isBundle) {
          final bundle = products[line.productId];
          return bundle != null &&
              bundle.onSale &&
              bundle.price != line.unitPrice;
        }
        final flavor = flavors[line.flavors.single.flavorId];
        return flavor != null &&
            flavor.onSale &&
            (flavor.productId != line.productId ||
                flavor.price != line.unitPrice);
      });

  /// Keranjang yang sama dengan nama, harga, dan sub kategori sekarang. Barang
  /// yang sudah tidak dijual tetap ada, karena harus dihapus sendiri. Begitu
  /// juga isi paket yang rasanya pindah, karena harus diganti sendiri.
  Cart updated(Cart cart) => cart.withLines([
        for (final line in cart.lines)
          line.isBundle ? _updatedBundle(line) : _updatedSingle(line),
      ]);

  CartLine _updatedBundle(CartLine line) => CartLine(
        id: line.id,
        productId: line.productId,
        productName: products[line.productId]?.name ?? line.productName,
        unitPrice: products[line.productId]?.price ?? line.unitPrice,
        isBundle: true,
        flavors: [
          for (final f in line.flavors)
            CartFlavor(
              flavorId: f.flavorId,
              productId: f.productId,
              name: flavors[f.flavorId]?.label ?? f.name,
              qty: f.qty,
            ),
        ],
      );

  CartLine _updatedSingle(CartLine line) {
    final old = line.flavors.single;
    final flavor = flavors[old.flavorId];
    if (flavor == null) return line;
    return CartLine(
      id: line.id,
      productId: flavor.productId,
      productName: products[flavor.productId]?.name ?? line.productName,
      unitPrice: flavor.price,
      isBundle: false,
      flavors: [
        CartFlavor(
          flavorId: flavor.id,
          productId: flavor.productId,
          name: flavor.label,
          qty: old.qty,
        ),
      ],
    );
  }

  Iterable<String> _problemsOf(CartLine line) =>
      line.isBundle ? _bundleProblems(line) : _singleProblems(line);

  Iterable<String> _singleProblems(CartLine line) sync* {
    final picked = line.flavors.single;
    final flavor = flavors[picked.flavorId];
    if (flavor == null) {
      yield 'Rasa ${picked.name} tidak tersedia.';
      return;
    }
    if (!flavor.onSale) {
      yield '${flavor.label} sudah tidak dijual. Hapus dari pesanan.';
      return;
    }
    if (picked.qty <= 0) yield 'Jumlah ${flavor.label} tidak valid.';
    if (flavor.productId != line.productId ||
        flavor.productId != picked.productId) {
      yield '${picked.name} sudah pindah ke '
          '${products[flavor.productId]?.name}. Perbarui pesanan dulu.';
    }
    if (flavor.price != line.unitPrice) {
      yield _priceChanged(flavor.label, line.unitPrice, flavor.price);
    }
  }

  Iterable<String> _bundleProblems(CartLine line) sync* {
    final bundle = products[line.productId];
    final price = bundle?.price;
    if (bundle == null || price == null || !bundle.onSale) {
      yield '${line.title} sudah tidak dijual. Hapus dari pesanan.';
      return;
    }
    final counts = <String, int>{};
    for (final f in line.flavors) {
      final flavor = flavors[f.flavorId];
      if (flavor == null) {
        yield 'Rasa ${f.name} tidak tersedia.';
        return;
      }
      if (!flavor.onSale) {
        yield '${flavor.label} di ${bundle.name} sudah tidak dijual. '
            'Ganti rasanya.';
      } else if (flavor.productId != f.productId) {
        yield '${f.name} di ${bundle.name} sudah pindah ke '
            '${products[flavor.productId]?.name}. Ganti rasanya.';
      }
      if (f.qty <= 0) yield 'Jumlah ${flavor.label} tidak valid.';
      counts[f.productId] = (counts[f.productId] ?? 0) + f.qty;
    }
    if (counts.length != bundle.needs.length ||
        bundle.needs.entries.any((e) => counts[e.key] != e.value)) {
      yield 'Pilihan rasa ${bundle.name} belum sesuai isinya.';
    }
    if (price != line.unitPrice) {
      yield _priceChanged(bundle.name, line.unitPrice, price);
    }
  }

  String _priceChanged(String name, int from, int to) =>
      'Harga $name berubah dari ${formatRupiah(from)} menjadi '
      '${formatRupiah(to)}. Perbarui pesanan dulu.';
}

/// Semua alasan [cart] tidak bisa dibayar; kosong bila bisa. Satu-satunya
/// aturan untuk peringatan di layar kasir dan untuk checkout.
List<String> cartProblems(Cart cart, MenuCatalog menu, Availability stock) =>
    {...menu.problemsOf(cart), ...stock.problemsOf(cart)}.toList();
