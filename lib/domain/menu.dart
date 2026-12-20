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

/// Nama lengkap yang disimpan dan dicetak: "Donat" + "Isi" -> "Donat Isi".
/// Awalan kategori yang ikut diketik tidak digandakan.
String subcategoryFullName(String category, String typed) =>
    '$category ${subcategoryName(category, typed)}';

/// Nama pendek sub kategori untuk tampilan dan tab: "Donat Topping" di
/// kategori "Donat" -> "Topping". Sub kategori bawaan menu lain bernama sama
/// dengan kategorinya dan tidak berubah.
String subcategoryName(String category, String fullName) {
  final prefix = '${category.toLowerCase()} ';
  return fullName.toLowerCase().startsWith(prefix)
      ? fullName.substring(prefix.length)
      : fullName;
}

/// Harga paket dibanding membeli isinya satuan.
enum BundleDeal { cheaper, same, pricier }

class BundlePriceCheck {
  const BundlePriceCheck({required this.price, required this.singlesTotal});

  final int price;

  /// Total isinya dengan harga sub kategori saat ini.
  final int singlesTotal;

  BundleDeal get deal => price < singlesTotal
      ? BundleDeal.cheaper
      : price == singlesTotal
          ? BundleDeal.same
          : BundleDeal.pricier;

  /// Boleh disimpan, tapi perlu diberi peringatan.
  bool get isWarning => deal == BundleDeal.pricier;

  /// Siap tampil, misal "Hemat Rp 5.000".
  String get label => switch (deal) {
        BundleDeal.cheaper => 'Hemat ${formatRupiah(singlesTotal - price)}',
        BundleDeal.same => 'Sama dengan beli satuan',
        BundleDeal.pricier =>
          'Lebih mahal ${formatRupiah(price - singlesTotal)}',
      };
}

/// Sub kategori atau paket seperti di database sekarang.
class CatalogProduct {
  const CatalogProduct({
    required this.id,
    required this.name,
    required this.price,
    required this.isBundle,
    required this.onSale,
    this.needs = const {},
  });

  final String id;
  final String name;
  final int price;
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
    required this.onSale,
  });

  final String id;
  final String productId;

  /// Lihat [flavorLabel].
  final String label;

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

  /// Yang membuat [cart] tidak bisa dibayar: harga lama, berhenti dijual, atau
  /// isi paket yang salah.
  List<String> problemsOf(Cart cart) =>
      {for (final line in cart.lines) ..._problemsOf(line)}.toList();

  /// Ada harga lama yang bisa diperbaiki dengan [updated].
  bool hasOldPrice(Cart cart) => cart.lines.any((line) {
        final product = products[line.productId];
        return product != null &&
            product.onSale &&
            product.price != line.unitPrice;
      });

  /// Keranjang yang sama dengan nama dan harga sekarang. Barang yang sudah
  /// tidak dijual tetap ada, karena harus dihapus sendiri.
  Cart updated(Cart cart) => cart.withLines([
        for (final line in cart.lines)
          CartLine(
            id: line.id,
            productId: line.productId,
            productName: products[line.productId]?.name ?? line.productName,
            unitPrice: products[line.productId]?.price ?? line.unitPrice,
            isBundle: line.isBundle,
            flavors: [
              for (final f in line.flavors)
                CartFlavor(
                  flavorId: f.flavorId,
                  productId: f.productId,
                  name: flavors[f.flavorId]?.label ?? f.name,
                  qty: f.qty,
                ),
            ],
          ),
      ]);

  Iterable<String> _problemsOf(CartLine line) sync* {
    final product = products[line.productId];
    if (product == null || !product.onSale) {
      yield '${line.title} sudah tidak dijual. Hapus dari pesanan.';
      return;
    }
    final counts = <String, int>{};
    for (final f in line.flavors) {
      final flavor = flavors[f.flavorId];
      if (flavor == null || flavor.productId != f.productId) {
        yield 'Rasa ${f.name} tidak tersedia.';
        return;
      }
      if (!flavor.onSale) {
        yield line.isBundle
            ? '${flavor.label} di ${product.name} sudah tidak dijual. '
                'Ganti rasanya.'
            : '${flavor.label} sudah tidak dijual. Hapus dari pesanan.';
      }
      if (f.qty <= 0) yield 'Jumlah ${flavor.label} tidak valid.';
      counts[f.productId] = (counts[f.productId] ?? 0) + f.qty;
    }
    final valid = line.isBundle == product.isBundle &&
        (product.isBundle
            ? counts.length == product.needs.length &&
                product.needs.entries.every((e) => counts[e.key] == e.value)
            : line.flavors.length == 1 && counts.containsKey(product.id));
    if (!valid) yield 'Pilihan rasa ${line.title} belum sesuai isinya.';
    if (product.price != line.unitPrice) {
      yield 'Harga ${product.name} berubah dari '
          '${formatRupiah(line.unitPrice)} menjadi '
          '${formatRupiah(product.price)}. Perbarui pesanan dulu.';
    }
  }
}

/// Semua alasan [cart] tidak bisa dibayar; kosong bila bisa. Satu-satunya
/// aturan untuk peringatan di layar kasir dan untuk checkout.
List<String> cartProblems(Cart cart, MenuCatalog menu, Availability stock) =>
    {...menu.problemsOf(cart), ...stock.problemsOf(cart)}.toList();
