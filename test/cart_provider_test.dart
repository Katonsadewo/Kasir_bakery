import 'dart:io';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/ids.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/domain/cart.dart';

import 'helpers.dart';

void main() {
  late TestShop shop;
  late ProviderContainer container;

  /// Wadah baru = aplikasi dibuka ulang.
  ProviderContainer openApp(TestShop shop) {
    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(shop.db),
      clockProvider.overrideWithValue(() => shop.now),
    ]);
    addTearDown(container.dispose);
    container.read(sessionProvider.notifier).start(shop.sari);
    return container;
  }

  setUp(() async {
    shop = await TestShop.open();
    await shop.shifts.openShift(user: shop.sari, openingCash: 0);
    await shop.produce({'Donat': 5, 'Bomboloni': 5});
    container = openApp(shop);
  });
  tearDown(() => shop.db.close());

  CartNotifier notifier() => container.read(cartProvider.notifier);
  Future<Cart> cart() => container.read(cartProvider.future);
  SingleWithFlavors topping() => shop.singles['Donat Topping']!;
  Flavor flavor(String name) => shop.flavors[name]!;
  Future<void> add(String name, [int qty = 1]) =>
      notifier().addSingle(topping(), flavor(name), qty: qty);
  Future<Shift> closeShift(User actor) async =>
      container.read(shiftRepositoryProvider).closeShift(
            actor: actor,
            shiftId: (await shop.shifts.watchOpenShift().first)!.shift.id,
            countedCash: 0,
            leftovers: shop.counts({'Donat': 5, 'Bomboloni': 5}),
          );

  BundleSelection oreos(int qty) => BundleSelection(
      needs: {topping().product.id: 3}, flavors: [shop.pick('Topping Oreo', qty)]);

  test('ketukan beruntun tidak hilang dan tidak melewati stok', () async {
    final results = await Future.wait([
      for (var i = 0; i < 7; i++)
        add('Topping Oreo').then((_) => true, onError: (_) => false),
    ]);
    expect(results.where((ok) => ok), hasLength(5));
    expect((await cart()).lines.single.qty, 5);
    // Batasnya stok induk, jadi rasa lain dari Donat juga ditolak.
    for (final name in ['Topping Oreo', 'Topping Meses mint']) {
      await expectLater(add(name),
          throwsApp('Stok Donat tinggal 5, sudah 5 di pesanan'));
    }
    await shop.produce({'Bomboloni': -5});
    await expectLater(
        notifier().addSingle(shop.singles['Bomboloni Classic']!,
            flavor('Bomboloni Classic Vanila')),
        throwsApp('Stok Bomboloni habis'));
  });

  test('menyetel jumlah: ditolak bila lewat stok, 0 menghapus', () async {
    await notifier().setSingleQty(topping(), flavor('Topping Oreo'), 4);
    await expectLater(
        notifier().setSingleQty(topping(), flavor('Topping Oreo'), 6),
        throwsApp('tinggal 5'));
    await expectLater(add('Topping Oreo', 0), throwsApp());
    final line = (await cart()).lines.single;
    expect(line.qty, 4);
    await notifier().changeLineQty(line.id, 1);
    await expectLater(notifier().changeLineQty(line.id, 1), throwsApp());
    await notifier().setLineQty(line.id, 2);
    expect((await cart()).total, 18000);
    await notifier().setSingleQty(topping(), flavor('Topping Oreo'), 0);
    expect((await cart()).isEmpty, isTrue);
  });

  test('paket: ikut batas stok, bisa diedit, dan harus lengkap', () async {
    final paket = shop.products['Paket 3 Topping']!;
    await add('Topping Oreo', 3);
    await expectLater(
        notifier().saveBundle(paket, oreos(3)), throwsApp('Stok Donat'));
    await expectLater(
        notifier().saveBundle(paket, oreos(2)), throwsApp('belum sesuai'));
    expect((await cart()).lines, hasLength(1));

    await notifier().setSingleQty(topping(), flavor('Topping Oreo'), 2);
    await notifier().saveBundle(paket, oreos(3));
    final lineId = (await cart()).lines.last.id;
    await notifier().saveBundle(
      paket,
      BundleSelection(needs: {
        topping().product.id: 3
      }, flavors: [
        shop.pick('Topping Oreo', 1),
        shop.pick('Topping Keju', 2),
      ]),
      lineId: lineId,
    );
    expect((await cart()).lines, hasLength(2));
    expect((await cart()).qtyOf(flavor('Topping Oreo').id), 3);
    expect((await cart()).total, 18000 + 25000);
    await notifier().removeLine(lineId);
    expect((await cart()).lines, hasLength(1));
  });

  /// Menjaga provider tampilan tetap hidup sampai datanya termuat.
  Future<void> watchAvailability() async {
    container.listen(availabilityProvider(null), (_, __) {});
    container.listen(cartProblemsProvider, (_, __) {});
    await container.read(todayStockProvider.future);
    await container.read(soldOutFlavorsProvider.future);
    await container.read(menuProvider.future);
    await cart();
  }

  Availability available([String? exceptLineId]) =>
      container.read(availabilityProvider(exceptLineId))!;
  List<String> problems() => container.read(cartProblemsProvider);

  test('paket yang diedit tidak menghitung dirinya dua kali', () async {
    final paket = shop.products['Paket 3 Topping']!;
    await watchAvailability();
    await notifier().saveBundle(paket, oreos(3));
    await notifier().addSingle(
        shop.singles['Donat Klasik']!, flavor('Klasik Original'),
        qty: 2);
    final donat = menuId('stock', 'Donat');
    final lineId = (await cart()).lines.first.id;
    expect(available().left(donat), 0);
    expect(available(lineId).left(donat), 3);
    expect(available(lineId).left(menuId('stock', 'Bomboloni')), 5);

    // Ganti semua rasa walau stok Donat sudah terpakai penuh.
    await notifier().saveBundle(
        paket,
        BundleSelection(
            needs: {topping().product.id: 3}, flavors: [shop.pick('Topping Keju', 3)]),
        lineId: lineId);
    expect((await cart()).pieces, 5);
    await expectLater(
        notifier().saveBundle(paket, oreos(3)), throwsApp('Stok Donat'));
  });

  test('stok induk berkurang: pesanan bermasalah, tetap bisa dikurangi',
      () async {
    await watchAvailability();
    await notifier().saveBundle(shop.products['Paket 3 Topping']!, oreos(3));
    await add('Topping Keju', 2);
    expect(problems(), isEmpty);

    await shop.produce({'Donat': -4});
    await pumpEventQueue();
    expect(available().left(menuId('stock', 'Donat')), 0);
    expect(problems(), ['Stok Donat tinggal 1, pesanan ini butuh 5.']);
    await expectLater(
        notifier().checkout(const PaymentInput.qris()), throwsApp('tinggal 1'));
    // Masih melebihi stok, tapi berkurang.
    await notifier().changeLineQty((await cart()).lines.last.id, -1);
    expect((await cart()).pieces, 4);
    await expectLater(
        notifier().changeLineQty((await cart()).lines.last.id, 1), throwsApp());
    await notifier().removeLine((await cart()).lines.first.id);
    expect(problems(), isEmpty);
    await notifier().checkout(const PaymentInput.qris());
  });

  test('rasa ditandai habis: tidak bisa ditambah, bisa dikurangi dan dihapus',
      () async {
    await watchAvailability();
    final paket = shop.products['Paket 3 Topping']!;
    await add('Topping Oreo', 2);
    await shop.markSoldOut('Topping Oreo');
    await pumpEventQueue();
    expect(available().isSoldOut(flavor('Topping Oreo').id), isTrue);
    expect(problems(), [contains('Topping Oreo ditandai habis')]);
    await expectLater(add('Topping Oreo'), throwsApp('ditandai habis'));
    await expectLater(
        notifier().saveBundle(paket, oreos(3)), throwsApp('ditandai habis'));
    await expectLater(notifier().checkout(const PaymentInput.qris()),
        throwsApp('ditandai habis'));

    final lineId = (await cart()).lines.single.id;
    await notifier().changeLineQty(lineId, -1);
    await add('Topping Keju');
    expect((await cart()).pieces, 2);
    await notifier().setSingleQty(topping(), flavor('Topping Oreo'), 0);
    expect((await cart()).lines.single.title, 'Topping Keju');
    expect(problems(), isEmpty);

    await shop.markSoldOut('Topping Oreo', soldOut: false);
    await add('Topping Oreo');
  });

  group('Draf', () {
    test('selamat setelah aplikasi ditutup dan layar dikunci', () async {
      await add('Topping Oreo', 2);
      await notifier().setNote('Kak Ayu');
      container.read(sessionProvider.notifier).lock();
      expect((await cart()).pieces, 2);
      final before = (await cart()).encode();
      container = openApp(shop);
      expect((await cart()).encode(), before);
    });

    test('selamat di berkas database yang dibuka ulang', () async {
      // Sengaja membuka database lebih dari sekali; berkas ditutup dulu.
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      addTearDown(
          () => driftRuntimeOptions.dontWarnAboutMultipleDatabases = false);
      final dir = Directory.systemTemp.createTempSync('kasir_tes');
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/tes.sqlite');
      final first = await TestShop.open(AppDatabase(NativeDatabase(file)));
      await first.settings
          .saveCartDraft(first.cart([first.single('Topping Oreo', 2)]));
      await first.db.close();

      final db = AppDatabase(NativeDatabase(file));
      addTearDown(db.close);
      final reopened =
          ProviderContainer(overrides: [databaseProvider.overrideWithValue(db)]);
      addTearDown(reopened.dispose);
      expect((await reopened.read(cartProvider.future)).pieces, 2);
    });

    test('rusak dianggap kosong dan keranjang tetap bisa dipakai', () async {
      await shop.db.into(shop.db.appSettings).insert(
          AppSettingsCompanion.insert(key: 'cart_draft', value: '{rusak'));
      expect((await cart()).isEmpty, isTrue);
      await add('Topping Oreo');
      expect((await shop.settings.cartDraft())!.pieces, 1);
    });

    test('yang sudah dibayar dibuang, id-nya tidak dipakai lagi', () async {
      final paid = shop.cart([shop.single('Topping Oreo', 1)]);
      await shop.sales.checkout(
          cashier: shop.sari, cart: paid, payment: const PaymentInput.qris());
      await shop.settings.saveCartDraft(paid);
      expect((await cart()).isEmpty, isTrue);
      expect((await cart()).id, isNot(paid.id));
      // Draf basi juga tidak boleh menghalangi tutup shift.
      await closeShift(shop.sari);
    });

    test('keranjang kosong menghapus draf dan catatannya', () async {
      Future<Iterable<String>> keys() async =>
          (await shop.db.select(shop.db.appSettings).get()).map((s) => s.key);
      await add('Topping Oreo');
      await notifier().setNote('Kak Ayu');
      expect(await keys(), contains('cart_draft'));
      await notifier().changeLineQty((await cart()).lines.single.id, -1);
      expect(await keys(), isNot(contains('cart_draft')));
      expect((await cart()).note, '');
    });
  });

  group('Bayar', () {
    test('berhasil: keranjang baru, tambahan setelahnya tidak hilang', () async {
      await add('Topping Oreo', 2);
      final oldId = (await cart()).id;
      final paying = notifier().checkout(const PaymentInput.cash(20000));
      final adding = add('Topping Keju');
      final saleId = await paying;
      await adding;
      expect(saleId, oldId);
      expect((await cart()).id, isNot(oldId));
      expect((await cart()).lines.single.title, 'Topping Keju');
      expect((await shop.settings.cartDraft())!.id, (await cart()).id);

      final receipt = await container.read(receiptProvider(saleId).future);
      expect(receipt.sale.total, 18000);
      expect(receipt.payment.changeAmount, 2000);
    });

    test('ketuk ganda hanya membuat satu transaksi', () async {
      await add('Topping Oreo');
      final ids = await Future.wait([
        notifier().checkout(const PaymentInput.qris()),
        notifier().checkout(const PaymentInput.qris()),
      ]);
      expect(ids.first, ids.last);
      expect(await shop.db.select(shop.db.sales).get(), hasLength(1));
    });

    test('gagal: keranjang utuh dan bisa dicoba lagi', () async {
      await add('Topping Oreo');
      final before = (await cart()).encode();
      await expectLater(notifier().checkout(const PaymentInput.cash(1000)),
          throwsApp('kurang'));
      container.read(sessionProvider.notifier).lock();
      await expectLater(
          notifier().checkout(const PaymentInput.qris()), throwsApp('PIN'));
      expect((await cart()).encode(), before);
      expect((await shop.settings.cartDraft())!.encode(), before);

      container.read(sessionProvider.notifier).start(shop.sari);
      await notifier().checkout(const PaymentInput.qris());
      expect((await cart()).isEmpty, isTrue);
    });
  });

  test('tutup shift menunggu tambahan yang masih disimpan lalu menolak',
      () async {
    final open = await shop.shifts.watchOpenShift().first;
    await cart();
    // Tanpa jeda di antara keduanya: draf belum sempat tertulis.
    final adding = add('Topping Oreo');
    await expectLater(
        container.read(shiftRepositoryProvider).closeShift(
            actor: shop.sari, shiftId: open!.shift.id, countedCash: 0),
        throwsApp('belum dibayar'));
    await adding;
    await expectLater(closeShift(shop.owner), throwsApp('belum dibayar'));
    // Owner bisa mengosongkan keranjang kasir lalu menutup shiftnya.
    container.read(sessionProvider.notifier).start(shop.owner);
    await notifier().clear();
    expect((await closeShift(shop.owner)).status, 'closed');
  });

  test('nama toko ikut berubah; hanya owner yang boleh', () async {
    container.listen(storeNameProvider, (_, __) {});
    expect(await container.read(storeNameProvider.future), 'Toko Donat');
    await shop.settings.setStoreName(actor: shop.owner, name: ' Donat Katon ');
    await pumpEventQueue();
    expect(container.read(storeNameProvider).value, 'Donat Katon');
    await expectLater(shop.settings.setStoreName(actor: shop.sari, name: 'X'),
        throwsApp('owner'));
    await expectLater(shop.settings.setStoreName(actor: shop.owner, name: ' '),
        throwsApp('wajib'));
  });

  test('paket disembunyikan bila jenis isinya nonaktif', () async {
    container.listen(menuProvider, (_, __) {});
    final all = await container.read(menuProvider.future);
    expect(all.bundles, hasLength(12));
    final mix =
        all.bundles.firstWhere((b) => b.product.name == 'Paket Mix Donat');
    expect(mix.needs, {
      shop.products['Donat Klasik']!.id: 3,
      shop.products['Donat Topping']!.id: 3,
    });
    await (shop.db.update(shop.db.products)
          ..where((t) => t.name.equals('Premium')))
        .write(const ProductsCompanion(isActive: Value(false)));
    await pumpEventQueue();
    expect(container.read(menuProvider).value!.bundles, hasLength(8));
  });

  testWidgets('tanggal bisnis berganti sendiri lewat tengah malam WIB',
      (tester) async {
    var now = DateTime.utc(2026, 12, 19, 16, 59, 30).millisecondsSinceEpoch;
    final clock = ProviderContainer(
        overrides: [clockProvider.overrideWithValue(() => now)]);
    final dates = <String>[];
    clock.listen(businessDateProvider, (_, date) => dates.add(date),
        fireImmediately: true);
    now += 30000;
    await tester.pump(const Duration(seconds: 30));
    await tester.pump();
    expect(dates, ['2026-12-19', '2026-12-20']);
    // Timer harus ikut mati; kalau tidak, testWidgets menggagalkan tes ini.
    clock.dispose();
  });

  testWidgets('stok dan tanda habis berganti sendiri lewat tengah malam WIB',
      (tester) async {
    await tester.runAsync(() async {
      shop.now = wib(19, 23, 59);
      await shop.markSoldOut('Topping Oreo');
    });
    // Detik terakhir tanggal 19.
    shop.now += 59000;
    final app = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(shop.db),
      clockProvider.overrideWithValue(() => shop.now),
    ]);
    app.listen(availabilityProvider(null), (_, __) {});
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump();
      }
    }

    await settle();
    String? block() => app.read(availabilityProvider(null))!.flavorBlock(
        productId: topping().product.id, flavorId: flavor('Topping Oreo').id);
    expect(block(), 'Habis hari ini');

    shop.now += 1000;
    await tester.pump(const Duration(seconds: 1));
    await settle();
    // Hari baru: tandanya hilang, tapi stok mulai dari 0.
    expect(app.read(soldOutFlavorsProvider).value, isEmpty);
    expect(block(), 'Stok Donat habis');
    await tester.runAsync(() => shop.produce({'Donat': 5}));
    await settle();
    expect(block(), isNull);
    app.dispose();
    await tester.pump(const Duration(milliseconds: 1));
  });
}
