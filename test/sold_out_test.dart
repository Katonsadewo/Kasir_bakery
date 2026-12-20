import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/repositories/device_repository.dart';
import 'package:kasir_donat/domain/availability.dart';
import 'package:kasir_donat/domain/cart.dart';

import 'helpers.dart';

void main() {
  group('Tanda habis', () {
    late TestShop shop;
    setUp(() async {
      shop = await TestShop.open();
      await shop.shifts.openShift(user: shop.sari, openingCash: 0);
      await shop.produce({'Donat': 10});
    });
    tearDown(() => shop.db.close());

    String id(String flavor) => shop.flavors[flavor]!.id;
    Future<List<FlavorMark>> marks() =>
        shop.db.select(shop.db.flavorMarks).get();
    Future<Set<String>> today() => shop.stock.soldOut('2026-12-19');

    test('ditandai, dibatalkan, dan tercatat; stok tidak berubah', () async {
      await shop.markSoldOut('Topping Oreo');
      expect(await today(), {id('Topping Oreo')});
      // Waktu yang sama persis: entri terakhir yang berlaku.
      await shop.markSoldOut('Topping Oreo', soldOut: false);
      expect(await today(), isEmpty);
      await shop.markSoldOut('Topping Oreo', actor: shop.owner);
      expect(await today(), {id('Topping Oreo')});
      expect((await shop.level('Donat')).available, 10);

      final saved = await marks();
      expect(saved.map((m) => m.status), ['sold_out', 'available', 'sold_out']);
      expect(saved.map((m) => m.userId),
          [shop.sari.id, shop.sari.id, shop.owner.id]);
      expect(saved.first.deviceId, await shop.settings.deviceId());
      expect(saved.first.createdAt, shop.now);

      final audit = await shop.audit('mark_sold_out');
      expect(audit, hasLength(2));
      expect(audit.first.entityId, id('Topping Oreo'));
      expect(jsonDecode(audit.first.detail!)['name'], 'Topping Oreo');
      expect(await shop.audit('mark_available'), hasLength(1));
    });

    test('status yang sama tidak menambah entri', () async {
      await shop.markSoldOut('Topping Oreo', soldOut: false);
      expect(await marks(), isEmpty);
      await Future.wait([
        shop.markSoldOut('Topping Oreo'),
        shop.markSoldOut('Topping Oreo'),
      ]);
      expect(await marks(), hasLength(1));
      expect(await shop.audit('mark_sold_out'), hasLength(1));
    });

    test('hilang sendiri tepat tengah malam WIB', () async {
      await shop.markSoldOut('Topping Oreo');
      shop.now = wib(20, 0) - 1;
      await expectLater(shop.sell([shop.single('Topping Oreo', 1)]),
          throwsApp('ditandai habis'));
      shop.now += 1;
      await shop.produce({'Donat': 1});
      await shop.sell([shop.single('Topping Oreo', 1)]);
      expect(await shop.stock.soldOut('2026-12-20'), isEmpty);
      // Riwayat tanggal 19 tetap ada.
      expect(await today(), {id('Topping Oreo')});
    });

    test('boleh di perangkat stok; pengguna nonaktif dan rasa salah ditolak',
        () async {
      await shop.forceRole(DeviceRole.stock);
      await shop.markSoldOut('Topping Oreo');
      final budi = await shop.addCashier('Budi', '2222');
      await shop.auth
          .setActive(actor: shop.owner, userId: budi.id, active: false);
      await expectLater(
          shop.markSoldOut('Topping Keju', actor: budi), throwsApp('nonaktif'));
      await expectLater(
          shop.stock.setFlavorSoldOut(
              actor: shop.sari, flavorId: 'x', soldOut: true),
          throwsApp('Rasa tidak ditemukan'));
      expect(await marks(), hasLength(1));
    });

    test('watchSoldOut ikut berubah', () async {
      final check = expectLater(
          shop.stock.watchSoldOut('2026-12-19').map((ids) => ids.length),
          emitsInOrder([0, 1, 0]));
      await pumpEventQueue();
      await shop.markSoldOut('Topping Oreo');
      await pumpEventQueue();
      await shop.markSoldOut('Topping Oreo', soldOut: false);
      await check;
    });
  });

  group('Yang bisa dijual', () {
    Availability stock({
      int donat = 10,
      int bomboloni = 10,
      Set<String> soldOut = const {},
      Map<String, int> inCart = const {},
    }) =>
        Availability(
          levels: {
            for (final (id, name, qty) in [
              ('d', 'Donat', donat),
              ('b', 'Bomboloni', bomboloni),
            ])
              id: StockLevel(
                  stockItemId: id, name: name, produced: qty, sold: 0),
          },
          soldOut: soldOut,
          stockItemOf: const {'gula': 'd', 'oreo': 'd', 'keju': 'd', 'vanila': 'b'},
          inCart: inCart,
        );
    const mixDonat = <BundleItemInfo>[
      (productId: 'klasik', name: 'Donat Klasik', qty: 3, flavorIds: ['gula']),
      (
        productId: 'topping',
        name: 'Donat Topping',
        qty: 3,
        flavorIds: ['oreo', 'keju']
      ),
    ];
    const withBomboloni = <BundleItemInfo>[
      (productId: 'klasik', name: 'Donat Klasik', qty: 3, flavorIds: ['gula']),
      (
        productId: 'classic',
        name: 'Bomboloni Classic',
        qty: 3,
        flavorIds: ['vanila']
      ),
    ];

    test('sisa dikurangi isi keranjang, tidak pernah minus', () {
      final s = stock(inCart: {'d': 4, 'b': 12});
      expect((s.left('d'), s.left('b')), (6, 0));
      expect((s.leftFor('oreo'), s.leftFor('tidak ada')), (6, 0));
    });

    test('rasa: alasan tidak bisa dipilih', () {
      String? block(Availability s) =>
          s.flavorBlock('oreo');
      expect(block(stock(donat: 1)), isNull);
      expect(block(stock(bomboloni: 0)), isNull);
      expect(block(stock(donat: 0)), 'Stok Donat habis');
      expect(block(stock(inCart: {'d': 10})), 'Semua Donat sudah di pesanan');
      expect(block(stock(soldOut: {'oreo'})), 'Habis hari ini');
    });

    test('paket: isi dijumlahkan per stok induk', () {
      expect(stock(donat: 6, bomboloni: 0).bundleBlock(mixDonat), isNull);
      expect(stock(donat: 5).bundleBlock(mixDonat),
          'Stok Donat tinggal 5, perlu 6');
      expect(stock(inCart: {'d': 5}).bundleBlock(mixDonat),
          'Stok Donat tinggal 5, perlu 6');
      expect(stock(donat: 3, bomboloni: 2).bundleBlock(withBomboloni),
          'Stok Bomboloni tinggal 2, perlu 3');
    });

    test('paket: terkunci hanya bila semua rasa satu jenisnya habis', () {
      expect(stock(soldOut: {'oreo'}).bundleBlock(mixDonat), isNull);
      expect(stock(soldOut: {'oreo', 'keju'}).bundleBlock(mixDonat),
          'Semua rasa Donat Topping habis');
      expect(stock(soldOut: {'oreo', 'keju'}).bundleBlock(withBomboloni),
          isNull);
    });

    test('cincin stok', () {
      StockRing ring(int carried, int produced,
              {int sold = 0, int discarded = 0, int adjusted = 0, int? left}) =>
          StockLevel(
            stockItemId: 'd',
            name: 'Donat',
            carried: carried,
            produced: produced,
            sold: sold,
            discarded: discarded,
            adjusted: adjusted,
          ).ring(left: left);
      expect(ring(10, 40, sold: 20, discarded: 10), (fill: 0.5, total: 40));
      // Sudah dikurangi isi keranjang.
      expect(ring(0, 40, sold: 20, left: 10), (fill: 0.25, total: 40));
      expect(ring(0, 40, adjusted: -30), (fill: 0.25, total: 40));
      expect(ring(0, 5, sold: 5), (fill: 0.0, total: 5));
      // Pembagi 0.
      expect(ring(0, 0), (fill: 0.0, total: 0));
      expect(ring(4, 0, discarded: 4), (fill: 0.0, total: 0));
      // Hitungan menemukan lebih banyak dari pembaginya.
      expect(ring(0, 3, adjusted: 2), (fill: 1.0, total: 5));
      expect(ring(0, 0, adjusted: 2, left: 1), (fill: 0.5, total: 2));
      // Pembagi minus: temuan hitungan lalu dibuang.
      expect(ring(0, 0, adjusted: 3, discarded: 3), (fill: 0.0, total: 0));
      expect(ring(0, 5, left: 9).fill, 1);
      expect(ring(0, 5, left: -1).fill, 0);
    });

    test('menu lain: stok per rasa, rasa lain tidak terpengaruh', () {
      const s = Availability(
        levels: {
          'sa': StockLevel(
              stockItemId: 'sa', name: 'Roti A', flavorId: 'a',
              produced: 2, sold: 0),
          'sb': StockLevel(
              stockItemId: 'sb', name: 'Roti B', flavorId: 'b',
              produced: 3, sold: 3),
          'sc': StockLevel(
              stockItemId: 'sc', name: 'Roti C', flavorId: 'c',
              produced: 2, sold: 0),
        },
        soldOut: {'c'},
        stockItemOf: {'a': 'sa', 'b': 'sb', 'c': 'sc', 'salah': 'hilang'},
      );
      expect(s.flavorBlock('a'), isNull);
      expect(s.flavorBlock('b'), 'Stok habis');
      expect(s.flavorBlock('c'), 'Habis hari ini');
      expect(s.flavorBlock('salah'), 'Stok tidak dikenal habis');
      expect(s.flavorBlock('tidak ada'), 'Stok tidak dikenal habis');
      expect(s.sharedLevels, isEmpty);
      expect(s.levelOf('a')!.name, 'Roti A');

      // Paket dari rasa dengan stok masing-masing: dijumlahkan, tanpa yang
      // ditandai habis.
      BundleItemInfo item(int qty) => (
            productId: 'roti',
            name: 'Roti',
            qty: qty,
            flavorIds: ['a', 'b', 'c'],
          );
      expect(s.bundleBlock([item(2)]), isNull);
      expect(s.bundleBlock([item(3)]), 'Stok Roti tinggal 2, perlu 3');
    });

    test('rasa yang tidak dikenal tidak bisa dijual', () {
      const cart = Cart(id: 'a', lines: [
        CartLine(
          id: 'x',
          productId: 'lain',
          productName: 'Lain',
          unitPrice: 1,
          isBundle: false,
          flavors: [
            CartFlavor(flavorId: 'f', productId: 'lain', name: 'Lain A', qty: 1),
          ],
        ),
      ]);
      expect(stock().problemsOf(cart), ['Rasa Lain A tidak tersedia.']);
      expect(() => stock().checkAdded(const Cart(id: 'a'), cart),
          throwsApp('tidak tersedia'));
    });
  });
}
