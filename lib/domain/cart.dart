// Aturan keranjang dan hitungan uang. Murni Dart supaya mudah dites.
import 'dart:convert';

import 'availability.dart';

/// "Donat Topping" -> "Topping"; nama lain tidak berubah.
String shortProductName(String name) =>
    name.startsWith('Donat ') ? name.substring('Donat '.length) : name;

/// Nama lengkap rasa, misal "Topping Oreo", karena nama rasa bisa kembar.
/// Bila nama rasanya sudah diawali nama jenisnya, tidak digandakan.
String flavorLabel(String productName, String flavorName) {
  final short = shortProductName(productName);
  return '$flavorName '.toLowerCase().startsWith('${short.toLowerCase()} ')
      ? flavorName
      : '$short $flavorName';
}

class CartFlavor {
  const CartFlavor({
    required this.flavorId,
    required this.productId,
    required this.name,
    required this.qty,
  });

  factory CartFlavor.fromJson(Map<String, dynamic> json) {
    final qty = json['qty'] as int;
    if (qty <= 0) throw const FormatException('Jumlah rasa tidak valid');
    return CartFlavor(
      flavorId: json['flavorId'] as String,
      productId: json['productId'] as String,
      name: json['name'] as String,
      qty: qty,
    );
  }

  final String flavorId;

  /// Jenis satuan pemilik rasa ini (misal id "Donat Topping").
  final String productId;

  /// Lihat [flavorLabel].
  final String name;
  final int qty;

  CartFlavor withQty(int qty) =>
      CartFlavor(flavorId: flavorId, productId: productId, name: name, qty: qty);

  Map<String, dynamic> toJson() => {
        'flavorId': flavorId,
        'productId': productId,
        'name': name,
        'qty': qty,
      };
}

/// Satu rasa satuan, atau satu paket beserta pilihan rasanya.
class CartLine {
  const CartLine({
    required this.id,
    required this.productId,
    required this.productName,
    required this.unitPrice,
    required this.isBundle,
    required this.flavors,
  });

  factory CartLine.fromJson(Map<String, dynamic> json) {
    final isBundle = json['isBundle'] as bool;
    final flavors = [
      for (final f in json['flavors'] as List)
        CartFlavor.fromJson(f as Map<String, dynamic>),
    ];
    if (flavors.isEmpty || (!isBundle && flavors.length != 1)) {
      throw const FormatException('Isi baris tidak valid');
    }
    return CartLine(
      id: json['id'] as String,
      productId: json['productId'] as String,
      productName: json['productName'] as String,
      unitPrice: json['unitPrice'] as int,
      isBundle: isBundle,
      flavors: flavors,
    );
  }

  final String id;
  final String productId;
  final String productName;
  final int unitPrice;
  final bool isBundle;
  final List<CartFlavor> flavors;

  /// Paket selalu 1 per baris.
  int get qty => isBundle ? 1 : flavors.single.qty;
  int get total => unitPrice * qty;
  int get pieces => flavors.fold<int>(0, (sum, f) => sum + f.qty);
  String get title => isBundle ? productName : flavors.single.name;

  CartLine _withFlavors(List<CartFlavor> flavors) => CartLine(
        id: id,
        productId: productId,
        productName: productName,
        unitPrice: unitPrice,
        isBundle: isBundle,
        flavors: flavors,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'productId': productId,
        'productName': productName,
        'unitPrice': unitPrice,
        'isBundle': isBundle,
        'flavors': [for (final f in flavors) f.toJson()],
      };
}

/// [id] menjadi id transaksi saat dibayar, sehingga pesanan yang sama tidak
/// mungkin tersimpan dua kali.
class Cart {
  const Cart({required this.id, this.lines = const [], this.note = ''});

  /// Draf yang rusak dianggap tidak ada (null).
  static Cart? tryDecode(String source) {
    try {
      final json = jsonDecode(source) as Map<String, dynamic>;
      return Cart(
        id: json['id'] as String,
        note: json['note'] as String,
        lines: [
          for (final l in json['lines'] as List)
            CartLine.fromJson(l as Map<String, dynamic>),
        ],
      );
    } catch (_) {
      return null;
    }
  }

  String encode() => jsonEncode({
        'id': id,
        'note': note,
        'lines': [for (final l in lines) l.toJson()],
      });

  final String id;
  final List<CartLine> lines;
  final String note;

  bool get isEmpty => lines.isEmpty;
  int get total => lines.fold<int>(0, (sum, l) => sum + l.total);
  int get pieces => lines.fold<int>(0, (sum, l) => sum + l.pieces);

  /// Jumlah pcs satu rasa di seluruh keranjang, termasuk yang di dalam paket.
  int qtyOf(String flavorId, {String? exceptLineId}) {
    var sum = 0;
    for (final line in lines) {
      if (line.id == exceptLineId) continue;
      for (final f in line.flavors) {
        if (f.flavorId == flavorId) sum += f.qty;
      }
    }
    return sum;
  }

  /// Jumlah pcs per [stockPoolOf], satuan dan isi paket. [stockItemOf]: lihat
  /// [Availability.stockItemOf].
  Map<String, int> stockTotals(Map<String, String?> stockItemOf,
      {String? exceptLineId}) {
    final totals = <String, int>{};
    for (final line in lines) {
      if (line.id == exceptLineId) continue;
      for (final f in line.flavors) {
        if (stockPoolOf(stockItemOf, f.productId) case final id?) {
          totals[id] = (totals[id] ?? 0) + f.qty;
        }
      }
    }
    return totals;
  }

  /// Jumlah pcs per rasa di seluruh keranjang.
  Map<String, int> get flavorTotals {
    final totals = <String, int>{};
    for (final f in lines.expand((l) => l.flavors)) {
      totals[f.flavorId] = (totals[f.flavorId] ?? 0) + f.qty;
    }
    return totals;
  }

  CartLine? lineById(String lineId) {
    for (final line in lines) {
      if (line.id == lineId) return line;
    }
    return null;
  }

  CartLine? singleLineOf(String flavorId) {
    for (final line in lines) {
      if (!line.isBundle && line.flavors.single.flavorId == flavorId) {
        return line;
      }
    }
    return null;
  }

  /// Menambah baris baru, atau mengganti baris dengan id yang sama.
  Cart put(CartLine line) {
    final exists = lines.any((l) => l.id == line.id);
    return withLines(exists
        ? [for (final l in lines) l.id == line.id ? line : l]
        : [...lines, line]);
  }

  /// Khusus satuan. Jumlah 0 menghapus barisnya.
  Cart setQty(String lineId, int qty) {
    if (qty <= 0) return remove(lineId);
    return withLines([
      for (final l in lines)
        l.id == lineId && !l.isBundle
            ? l._withFlavors([l.flavors.single.withQty(qty)])
            : l,
    ]);
  }

  Cart remove(String lineId) => withLines([
        for (final l in lines)
          if (l.id != lineId) l,
      ]);

  Cart withNote(String note) => Cart(id: id, lines: lines, note: note.trim());

  Cart withLines(List<CartLine> lines) =>
      Cart(id: id, lines: lines, note: note);
}

/// Rasa yang sedang dipilih untuk satu paket. Tidak berubah di tempat: [add]
/// dan [remove] mengembalikan pilihan baru.
class BundleSelection {
  const BundleSelection({required this.needs, this.flavors = const []});

  /// Isi paket: id jenis satuan -> jumlah pcs.
  final Map<String, int> needs;
  final List<CartFlavor> flavors;

  int qtyOf(String flavorId) => _sum((f) => f.flavorId == flavorId);

  /// Jumlah yang sudah dipilih untuk satu jenis.
  int countOf(String productId) => _sum((f) => f.productId == productId);

  /// Jumlah yang masih harus dipilih untuk satu jenis.
  int missingOf(String productId) =>
      (needs[productId] ?? 0) - countOf(productId);

  /// Sisa stok induk jenis ini setelah dikurangi semua pilihan di paket ini
  /// yang memakai induk yang sama (Klasik dan Topping berbagi Donat). [stock]
  /// tidak boleh sudah menghitung paket ini; lihat availabilityProvider.
  int leftOf(String productId, Availability stock) {
    final pool = stock.poolOf(productId);
    final left = stock.leftFor(productId) -
        _sum((f) => stock.poolOf(f.productId) == pool);
    return left < 0 ? 0 : left;
  }

  /// Rasa yang ditandai habis tidak bisa ditambah, tapi bisa dikurangi.
  bool canAdd({
    required String flavorId,
    required String productId,
    required Availability stock,
  }) =>
      missingOf(productId) > 0 &&
      !stock.isSoldOut(flavorId) &&
      leftOf(productId, stock) > 0;

  /// Menambah 1 pcs. Tidak berubah bila [canAdd] salah.
  BundleSelection add({
    required String flavorId,
    required String productId,
    required String name,
    required Availability stock,
  }) {
    if (!canAdd(flavorId: flavorId, productId: productId, stock: stock)) {
      return this;
    }
    final qty = qtyOf(flavorId);
    return _withFlavors(qty > 0
        ? [
            for (final f in flavors)
              f.flavorId == flavorId ? f.withQty(qty + 1) : f,
          ]
        : [
            ...flavors,
            CartFlavor(
                flavorId: flavorId, productId: productId, name: name, qty: 1),
          ]);
  }

  /// Mengurangi 1 pcs.
  BundleSelection remove(String flavorId) => _withFlavors([
        for (final f in flavors)
          if (f.flavorId != flavorId)
            f
          else if (f.qty > 1)
            f.withQty(f.qty - 1),
      ]);

  /// Benar hanya bila jumlah tiap jenis pas, tanpa jenis lain.
  bool get isComplete =>
      needs.isNotEmpty &&
      needs.keys.every((id) => missingOf(id) == 0) &&
      flavors.every((f) => needs.containsKey(f.productId));

  int _sum(bool Function(CartFlavor) test) =>
      flavors.where(test).fold<int>(0, (sum, f) => sum + f.qty);

  BundleSelection _withFlavors(List<CartFlavor> flavors) =>
      BundleSelection(needs: needs, flavors: flavors);
}

/// Cara bayar: tunai dengan uang diterima, atau QRIS fisik toko.
class PaymentInput {
  const PaymentInput.cash(int this.cashReceived)
      : method = 'cash',
        reference = null;
  const PaymentInput.qris({this.reference})
      : method = 'qris',
        cashReceived = null;

  final String method;
  final int? cashReceived;
  final String? reference;
}

/// Pilihan cepat uang diterima: uang pas, lalu pembulatan ke atas ke pecahan
/// yang lazim.
List<int> quickCashOptions(int total) {
  final options = <int>{total};
  for (final note in const [5000, 10000, 20000, 50000, 100000]) {
    options.add((total + note - 1) ~/ note * note);
  }
  return options.toList()..sort();
}
