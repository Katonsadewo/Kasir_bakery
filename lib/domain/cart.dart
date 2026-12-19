// Aturan keranjang dan hitungan uang. Murni Dart supaya mudah dites.

/// "Donat Topping" -> "Topping"; nama lain tidak berubah.
String shortProductName(String name) =>
    name.startsWith('Donat ') ? name.substring('Donat '.length) : name;

class CartFlavor {
  const CartFlavor({
    required this.flavorId,
    required this.productId,
    required this.name,
    required this.qty,
  });

  final String flavorId;

  /// Jenis satuan pemilik rasa ini (misal id "Donat Topping").
  final String productId;

  /// Nama lengkap, misal "Topping Oreo", karena nama rasa bisa kembar.
  final String name;
  final int qty;

  CartFlavor withQty(int qty) =>
      CartFlavor(flavorId: flavorId, productId: productId, name: name, qty: qty);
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
}

/// [id] menjadi id transaksi saat dibayar, sehingga pesanan yang sama tidak
/// mungkin tersimpan dua kali.
class Cart {
  const Cart({required this.id, this.lines = const [], this.note = ''});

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
    return _withLines(exists
        ? [for (final l in lines) l.id == line.id ? line : l]
        : [...lines, line]);
  }

  /// Khusus satuan. Jumlah 0 menghapus barisnya.
  Cart setQty(String lineId, int qty) {
    if (qty <= 0) return remove(lineId);
    return _withLines([
      for (final l in lines)
        l.id == lineId && !l.isBundle
            ? l._withFlavors([l.flavors.single.withQty(qty)])
            : l,
    ]);
  }

  Cart remove(String lineId) => _withLines([
        for (final l in lines)
          if (l.id != lineId) l,
      ]);

  Cart withNote(String note) => Cart(id: id, lines: lines, note: note.trim());

  Cart _withLines(List<CartLine> lines) =>
      Cart(id: id, lines: lines, note: note);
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
  return (options.toList()..sort()).take(5).toList();
}
