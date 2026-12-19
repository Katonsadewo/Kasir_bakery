import 'package:drift/drift.dart' show TableInfo, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/repositories/auth_repository.dart';
import 'package:kasir_donat/data/seed.dart';
import 'package:kasir_donat/domain/cart.dart';

import 'helpers.dart';

void main() {
  late TestShop shop;
  late AppDatabase db;

  setUp(() async {
    shop = await TestShop.open();
    db = shop.db;
    await shop.shifts.openShift(user: shop.sari, openingCash: 100000);
    await shop.produce({for (final name in shop.flavors.keys) name: 10});
  });
  tearDown(() => db.close());

  Future<void> expectNothingSaved() async {
    for (final TableInfo table in [
      db.sales,
      db.saleItems,
      db.saleItemFlavors,
      db.payments,
      db.syncOutbox,
    ]) {
      expect(await db.select(table).get(), isEmpty,
          reason: table.actualTableName);
    }
  }

  test('tunai: semua baris, kembalian, dan struk tersimpan', () async {
    final cart = shop.cart([
      shop.single('Klasik Gula halus', 2),
      shop.bundle('Paket 3 Topping', {'Topping Oreo': 2, 'Topping Keju': 1}),
    ]).withNote(' Kak Ayu ');
    final id = await shop.sales.checkout(
        cashier: shop.sari,
        cart: cart,
        payment: const PaymentInput.cash(50000));
    expect(id, cart.id);

    final receipt = await shop.sales.receiptOf(id, viewer: shop.sari);
    expect(receipt.storeName, 'Toko Donat');
    expect(receipt.cashierName, 'Sari');
    expect(receipt.sale.total, 37000);
    expect(receipt.sale.businessDate, '2026-12-19');
    expect(receipt.sale.note, 'Kak Ayu');
    expect(receipt.payment.method, 'cash');
    expect(receipt.payment.amount, 37000);
    expect(receipt.payment.cashReceived, 50000);
    expect(receipt.payment.changeAmount, 13000);
    expect(receipt.items.map((i) => (i.isBundle, i.item.lineTotal)),
        [(false, 12000), (true, 25000)]);
    expect(receipt.items.last.flavors.map((f) => (f.flavorName, f.qty)),
        [('Topping Oreo', 2), ('Topping Keju', 1)]);
  });

  test('uang pas diterima, kurang seribu ditolak', () async {
    await expectLater(
        shop.sell([shop.single('Topping Oreo', 1)],
            payment: const PaymentInput.cash(8000)),
        throwsApp('kurang'));
    await expectNothingSaved();
    final id = await shop.sell([shop.single('Topping Oreo', 1)],
        payment: const PaymentInput.cash(9000));
    expect((await shop.sales.receiptOf(id, viewer: shop.sari)).payment.changeAmount, 0);
  });

  test('QRIS tanpa uang diterima; referensi kosong tidak disimpan', () async {
    final id = await shop.sell([shop.single('Topping Oreo', 1)],
        payment: const PaymentInput.qris(reference: ' '));
    final payment = (await shop.sales.receiptOf(id, viewer: shop.sari)).payment;
    expect(payment.method, 'qris');
    expect(payment.amount, 9000);
    expect(payment.cashReceived, isNull);
    expect(payment.changeAmount, isNull);
    expect(payment.reference, isNull);
  });

  test('setiap paket bisa dijual dengan harga dari owner', () async {
    for (final (name, price, items) in seedBundles) {
      // Bagi rata ke beberapa rasa supaya cukup dengan stok 10 per rasa.
      final picks = <String, int>{};
      for (final (single, qty) in items) {
        final names = [
          for (final f in seedFlavors[single]!) flavorLabel(single, f),
        ];
        for (var i = 0; i < qty; i++) {
          final flavor = names[i % names.length];
          picks[flavor] = (picks[flavor] ?? 0) + 1;
        }
      }
      await shop.produce(picks);
      final id = await shop.sell([shop.bundle(name, picks)]);
      expect((await shop.sales.receiptOf(id, viewer: shop.sari)).sale.total, price, reason: name);
    }
  });

  test('isi paket kurang, lebih, atau jenis salah ditolak', () async {
    for (final picks in [
      {'Klasik Original': 3, 'Topping Oreo': 2},
      {'Klasik Original': 3, 'Topping Oreo': 4},
      {'Klasik Original': 2, 'Topping Oreo': 4},
      {'Klasik Original': 6},
      {'Klasik Original': 3, 'Bomboloni Classic Vanila': 3},
      {
        'Klasik Original': 3,
        'Topping Oreo': 3,
        'Bomboloni Classic Vanila': 1,
      },
    ]) {
      await expectLater(shop.sell([shop.bundle('Paket Mix Donat', picks)]),
          throwsApp('belum sesuai'), reason: '$picks');
    }
    await expectNothingSaved();
  });

  test('stok: paket dan satuan dengan rasa sama dijumlahkan', () async {
    final paket = shop.bundle('Paket 3 Topping', {'Topping Oreo': 3});
    await expectLater(shop.sell([paket, shop.single('Topping Oreo', 8)]),
        throwsApp('Stok Topping Oreo tinggal 10'));
    await expectNothingSaved();
    await shop.sell([paket, shop.single('Topping Oreo', 7)]);
    expect((await shop.level('Topping Oreo')).available, 0);
    await expectLater(
        shop.sell([shop.single('Topping Oreo', 1)]), throwsApp('tinggal 0'));
  });

  test('gagal di langkah terakhir membatalkan semuanya', () async {
    final cart = shop.cart([shop.single('Topping Oreo', 1)]);
    await shop.settings.saveCartDraft(cart);
    await db.customStatement("CREATE TRIGGER gagal BEFORE INSERT ON payments "
        "BEGIN SELECT RAISE(ABORT, 'gagal'); END");
    await expectLater(
        shop.sales.checkout(
            cashier: shop.sari,
            cart: cart,
            payment: const PaymentInput.qris()),
        throwsA(anything));
    await expectNothingSaved();
    expect((await shop.level('Topping Oreo')).available, 10);
    expect((await shop.settings.cartDraft())?.id, cart.id);
  });

  test('keranjang yang sama tidak tersimpan dua kali', () async {
    final cart = shop.cart([shop.single('Topping Oreo', 2)]);
    Future<String> pay() => shop.sales.checkout(
        cashier: shop.sari, cart: cart, payment: const PaymentInput.qris());
    expect(await Future.wait([pay(), pay()]), [cart.id, cart.id]);
    expect(await pay(), cart.id);
    expect(await db.select(db.sales).get(), hasLength(1));
    expect(await db.select(db.payments).get(), hasLength(1));
    expect((await shop.level('Topping Oreo')).available, 8);
  });

  test('nomor struk berurutan dan mulai lagi tiap hari', () async {
    Future<String> receiptNo() async =>
        (await shop.sales.receiptOf(
                await shop.sell([shop.single('Topping Oreo', 1)]),
                viewer: shop.sari))
            .sale
            .receiptNo;
    final code = (await shop.settings.deviceId()).substring(0, 3).toUpperCase();
    expect(await receiptNo(), '$code-20261219-001');
    expect(await receiptNo(), '$code-20261219-002');
    // Void tidak membuat nomor terpakai ulang.
    await db.update(db.sales).write(const SalesCompanion(status: Value('voided')));
    expect(await receiptNo(), '$code-20261219-003');
    shop.now += 24 * 60 * 60 * 1000;
    await shop.produce({'Topping Oreo': 1});
    expect(await receiptNo(), '$code-20261220-001');
  });

  test('wajib punya shift terbuka milik sendiri', () async {
    final budi = await shop.auth.addUser(
        actor: shop.owner, name: 'Budi', role: roleCashier, pin: '2222');
    final cart = shop.cart([shop.single('Topping Oreo', 1)]);
    for (final user in [budi, shop.owner]) {
      await expectLater(
          shop.sales.checkout(
              cashier: user, cart: cart, payment: const PaymentInput.qris()),
          throwsApp('shift'));
    }
    final open = await shop.shifts.watchOpenShift().first;
    await shop.shifts.closeShift(
        actor: shop.sari,
        shiftId: open!.shift.id,
        countedCash: 100000,
        leftovers:
            shop.counts({for (final name in shop.flavors.keys) name: 10}));
    await expectLater(
        shop.sell([shop.single('Topping Oreo', 1)]), throwsApp('shift'));
    await expectNothingSaved();
  });

  test('keranjang kosong, harga berubah, dan menu nonaktif ditolak', () async {
    await expectLater(shop.sell([]), throwsApp('kosong'));

    final line = shop.single('Topping Oreo', 1);
    final topping =
        db.update(db.products)..where((t) => t.name.equals('Donat Topping'));
    await topping.write(const ProductsCompanion(price: Value(9500)));
    await expectLater(shop.sell([line]), throwsApp('berubah'));

    // Jenis nonaktif juga tidak boleh lolos lewat paket.
    await topping.write(const ProductsCompanion(
        price: Value(9000), isActive: Value(false)));
    await expectLater(shop.sell([line]), throwsApp('tidak dijual'));
    await expectLater(
        shop.sell([
          shop.bundle('Paket 3 Topping', {'Topping Oreo': 3})
        ]),
        throwsApp('tidak tersedia'));
    await expectNothingSaved();
  });

  test('nama diambil dari database, lalu tidak berubah lagi', () async {
    final line = shop.single('Topping Oreo', 1);
    final stale = CartLine(
      id: line.id,
      productId: line.productId,
      productName: 'Nama lama',
      unitPrice: line.unitPrice,
      isBundle: false,
      flavors: [
        CartFlavor(
            flavorId: line.flavors.single.flavorId,
            productId: line.productId,
            name: 'Rasa lama',
            qty: 1),
      ],
    );
    final id = await shop.sell([stale]);

    await db.update(db.products).write(
        const ProductsCompanion(name: Value('Baru'), price: Value(1)));
    await db.update(db.flavors).write(const FlavorsCompanion(name: Value('Baru')));
    final item = (await shop.sales.receiptOf(id, viewer: shop.sari)).items.single;
    expect(item.item.productName, 'Donat Topping');
    expect(item.item.unitPrice, 9000);
    expect(item.item.lineTotal, 9000);
    expect(item.flavors.single.flavorName, 'Topping Oreo');
  });

  test('penjualan masuk ke kas yang diharapkan shift', () async {
    await shop.sell([shop.single('Topping Oreo', 2)],
        payment: const PaymentInput.cash(100000));
    await shop.sell([shop.single('Topping Keju', 1)]);
    final open = await shop.shifts.watchOpenShift().first;
    final summary = await shop.shifts.summaryOf(open!.shift.id);
    expect(summary.expectedCash, 118000);
    expect(summary.qrisSales, 9000);
  });
}
