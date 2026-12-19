import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/time.dart';
import 'package:kasir_donat/domain/availability.dart';
import 'package:kasir_donat/domain/cart.dart';

CartFlavor flavor(String id, int qty, {String product = 'topping'}) =>
    CartFlavor(flavorId: id, productId: product, name: 'Rasa $id', qty: qty);

CartLine single(String id, int qty) => CartLine(
      id: 'baris-$id',
      productId: 'topping',
      productName: 'Donat Topping',
      unitPrice: 9000,
      isBundle: false,
      flavors: [flavor(id, qty)],
    );

final bundle = CartLine(
  id: 'paket',
  productId: 'paket-3',
  productName: 'Paket 3 Topping',
  unitPrice: 25000,
  isBundle: true,
  flavors: [flavor('oreo', 2), flavor('keju', 1)],
);

void main() {
  final cart = Cart(id: 'a', lines: [single('oreo', 2), bundle], note: 'Kak Ayu');

  group('Keranjang', () {
    test('total dan jumlah pcs; harga paket tetap', () {
      expect(cart.total, 2 * 9000 + 25000);
      expect(cart.pieces, 5);
    });

    test('rasa yang sama di satuan dan paket dijumlahkan', () {
      expect(cart.qtyOf('oreo'), 4);
      expect(cart.qtyOf('oreo', exceptLineId: 'paket'), 2);
      expect(cart.flavorTotals, {'oreo': 4, 'keju': 1});
      expect(cart.stockTotals({'topping': 'donat'}), {'donat': 5});
      expect(cart.stockTotals({'topping': 'donat'}, exceptLineId: 'paket'),
          {'donat': 2});
    });

    test('ubah jumlah: 0 menghapus, paket tidak terpengaruh', () {
      expect(cart.setQty('baris-oreo', 5).total, 5 * 9000 + 25000);
      expect(cart.setQty('baris-oreo', 0).lines.single.id, 'paket');
      expect(cart.setQty('paket', 3).total, cart.total);
    });

    test('put mengganti baris dengan id sama di tempatnya', () {
      final next = cart.put(single('oreo', 1));
      expect(next.lines.map((l) => l.id), ['baris-oreo', 'paket']);
      expect(next.total, 9000 + 25000);
    });
  });

  group('Draf', () {
    test('simpan lalu baca menghasilkan keranjang yang sama', () {
      final read = Cart.tryDecode(cart.encode())!;
      expect(read.encode(), cart.encode());
      expect(read.total, cart.total);
      expect(read.note, 'Kak Ayu');
      expect(read.lines.last.isBundle, isTrue);
    });

    test('draf rusak dianggap tidak ada', () {
      for (final source in [
        '',
        'bukan json',
        '[]',
        'null',
        '{"id":"a"}',
        '{"id":"a","note":"","lines":[{}]}',
        // Jumlah minus.
        Cart(id: 'a', lines: [single('oreo', -1)]).encode(),
      ]) {
        expect(Cart.tryDecode(source), isNull, reason: source);
      }
    });
  });

  group('Pilih rasa paket', () {
    const empty = BundleSelection(needs: {'klasik': 1, 'topping': 2});

    Availability stock(int donat, {Set<String> soldOut = const {}}) =>
        Availability(
          levels: {
            'donat': StockLevel(
                stockItemId: 'donat', name: 'Donat', produced: donat, sold: 0),
          },
          soldOut: soldOut,
          stockItemOf: const {'klasik': 'donat', 'topping': 'donat'},
        );
    BundleSelection add(BundleSelection s, String id, String product,
            {Availability? from}) =>
        s.add(
            flavorId: id,
            productId: product,
            name: id,
            stock: from ?? stock(99));

    test('lengkap hanya bila jumlah tiap jenis pas', () {
      var s = add(add(empty, 'oreo', 'topping'), 'oreo', 'topping');
      expect(s.isComplete, isFalse);
      expect(s.missingOf('klasik'), 1);
      s = add(s, 'gula', 'klasik');
      expect(s.isComplete, isTrue);
      expect(s.qtyOf('oreo'), 2);
      expect(s.remove('oreo').isComplete, isFalse);
      expect(s.remove('gula').flavors.map((f) => f.flavorId), ['oreo']);
    });

    test('tidak bisa melebihi isi per jenis atau memakai jenis lain', () {
      final s = add(add(empty, 'gula', 'klasik'), 'susu', 'klasik');
      expect(s.countOf('klasik'), 1);
      expect(add(empty, 'vanila', 'bomboloni').flavors, isEmpty);
    });

    test('tidak bisa melebihi sisa stok', () {
      final s = add(add(empty, 'oreo', 'topping', from: stock(1)), 'oreo',
          'topping', from: stock(1));
      expect(s.qtyOf('oreo'), 1);
      expect(add(empty, 'oreo', 'topping', from: stock(0)).flavors, isEmpty);
    });

    test('Klasik dan Topping berbagi sisa Donat, bukan per rasa', () {
      final two = stock(2);
      var s = add(empty, 'gula', 'klasik', from: two);
      expect(s.leftOf('topping', two), 1);
      s = add(s, 'oreo', 'topping', from: two);
      expect(s.leftOf('topping', two), 0);
      expect(s.missingOf('topping'), 1);
      expect(s.canAdd(flavorId: 'keju', productId: 'topping', stock: two),
          isFalse);
      // Setelah satu dibuang, jatahnya bisa dipakai jenis lain.
      s = add(s.remove('gula'), 'keju', 'topping', from: two);
      expect(s.countOf('topping'), 2);
    });

    test('rasa yang ditandai habis tidak bisa ditambah, bisa dikurangi', () {
      final s = add(empty, 'oreo', 'topping');
      final out = stock(99, soldOut: {'oreo'});
      expect(add(s, 'oreo', 'topping', from: out).qtyOf('oreo'), 1);
      expect(add(s, 'keju', 'topping', from: out).qtyOf('keju'), 1);
      expect(s.remove('oreo').flavors, isEmpty);
    });

    test('isi berlebih atau jenis salah dari luar tidak dianggap lengkap', () {
      expect(
          BundleSelection(needs: const {'topping': 2}, flavors: [flavor('a', 3)])
              .isComplete,
          isFalse);
      expect(
          BundleSelection(needs: const {
            'topping': 1
          }, flavors: [
            flavor('a', 1),
            flavor('b', 1, product: 'klasik'),
          ]).isComplete,
          isFalse);
    });
  });

  test('pilihan uang cepat: uang pas sampai kelipatan 100.000', () {
    expect(quickCashOptions(101000),
        [101000, 105000, 110000, 120000, 150000, 200000]);
    expect(quickCashOptions(16000), [16000, 20000, 50000, 100000]);
    expect(quickCashOptions(100000), [100000]);
  });

  test('nama lengkap rasa', () {
    expect(flavorLabel('Donat Topping', 'Oreo'), 'Topping Oreo');
    expect(flavorLabel('Bomboloni Classic', 'Vanila'), 'Bomboloni Classic Vanila');
  });

  test('sisa waktu sampai tengah malam WIB', () {
    int utc(int hour, [int minute = 0]) =>
        DateTime.utc(2026, 12, 19, hour, minute).millisecondsSinceEpoch;
    expect(untilNextBusinessDate(utc(16, 59)), const Duration(minutes: 1));
    expect(untilNextBusinessDate(utc(17)), const Duration(days: 1));
  });
}
