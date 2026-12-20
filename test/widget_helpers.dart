import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/domain/cart.dart';
import 'package:kasir_donat/features/cashier/cash_keypad.dart';
import 'package:kasir_donat/features/cashier/cashier_screen.dart';
import 'package:kasir_donat/features/cashier/cashier_tabs.dart';
import 'package:kasir_donat/features/cashier/flavor_grid.dart';
import 'package:kasir_donat/features/cashier/stock_bar.dart';
import 'package:kasir_donat/main.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';

const phone = Size(360, 640);
const tablet = Size(1280, 800);

/// Huruf asli aplikasi. Huruf bawaan tes jauh lebih lebar, jadi hanya dengan ini
/// tulisan yang terpotong di perangkat ketahuan.
Future<void> loadAppFonts() async {
  final jakarta = FontLoader('PlusJakartaSans');
  for (final weight in ['Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    jakarta.addFont(
        rootBundle.load('assets/fonts/PlusJakartaSans-$weight.ttf'));
  }
  await jakarta.load();
  await (FontLoader('MaterialIcons')
        ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
      .load();
}

/// Aplikasi utuh di atas database contoh, sudah masuk sebagai [user].
class AppTester {
  AppTester._(this.tester, this.shop, this.container);

  final WidgetTester tester;
  final TestShop shop;
  final ProviderContainer container;

  static Future<AppTester> start(
    WidgetTester tester, {
    Map<String, int> stock = const {},
    bool openShift = true,
    bool asOwner = false,
    Size size = phone,
    double textScale = 1,
    Future<void> Function(TestShop shop)? arrange,
    List<Override> overrides = const [],
    bool settle = true,
  }) async {
    WidgetController.hitTestWarningShouldBeFatal = true;
    await initializeDateFormatting('id_ID');
    final shop = (await tester.runAsync(() async {
      final shop = await TestShop.open();
      if (openShift) {
        await shop.shifts.openShift(user: shop.sari, openingCash: 100000);
      }
      if (stock.isNotEmpty) await shop.produce(stock);
      await arrange?.call(shop);
      return shop;
    }))!;

    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    final container = ProviderContainer(overrides: [
      databaseProvider.overrideWithValue(shop.db),
      clockProvider.overrideWithValue(() => shop.now),
      ...overrides,
    ]);
    container
        .read(sessionProvider.notifier)
        .start(asOwner ? shop.owner : shop.sari);
    final app = AppTester._(tester, shop, container);
    await tester.pumpWidget(UncontrolledProviderScope(
        container: container, child: const KasirDonatApp()));
    if (settle) await app.settle();
    return app;
  }

  /// Memberi waktu pada database sungguhan, lalu menyelesaikan animasi.
  Future<void> settle() async {
    for (var i = 0; i < 4; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();
  }

  /// Wajib di akhir tes: membuang layar, timer, stream, dan database.
  Future<void> close() async {
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    await tester.pump(const Duration(milliseconds: 1));
    await tester.runAsync(shop.db.close);
  }

  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settle();
  }

  /// Menggulir daftar sampai [finder] ada di layar.
  Future<void> reveal(Finder finder) async {
    await tester.scrollUntilVisible(finder, 150,
        scrollable: find
            .descendant(
                of: find.byType(ListView).last,
                matching: find.byType(Scrollable))
            .first);
    await settle();
  }

  Future<void> tapText(String text) => tap(find.text(text));

  Future<void> longPress(Finder finder) async {
    await tester.longPress(finder);
    await settle();
  }

  Future<void> type(Finder finder, String text) async {
    await tester.enterText(finder, text);
    await settle();
  }

  /// Mengetik [pin] di PinPad lalu menekan OK.
  Future<void> typePin(String pin) async {
    for (final digit in pin.split('')) {
      await tap(find.widgetWithText(FilledButton, digit));
    }
    await tapText('OK');
  }

  /// Mengunci aplikasi seperti kunci otomatis.
  Future<void> lock() async {
    container.read(sessionProvider.notifier).lock();
    await settle();
  }

  /// Menekan [button] lalu mengunci saat itu juga, sehingga penyimpanan
  /// selesai selagi layarnya masih dalam animasi menutup.
  Future<void> tapAndLock(Finder button) async {
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    container.read(sessionProvider.notifier).lock();
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 5));
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    await settle();
  }

  /// Mengunci, lalu masuk sebagai [user].
  Future<void> switchTo(User user) async {
    await lock();
    container.read(sessionProvider.notifier).start(user);
    await settle();
  }

  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await settle();
  }

  Future<void> openCashier() async {
    await tapText('Mulai jualan');
    expect(find.byType(CashierScreen), findsOneWidget);
  }

  /// Tab kasir, atau tab layar lain.
  Future<void> openTab(String label) => tap(find.descendant(
      of: find.byWidgetPredicate((w) => w is CashierTabs || w is TabBar),
      matching: find.text(label)));

  /// Menekan tombol angka di layar pembayaran, misal ['1', '0', '000'].
  Future<void> pressKeys(List<String> keys) async {
    for (final key in keys) {
      await tap(find.descendant(
          of: find.byType(CashKeypad), matching: find.text(key)));
    }
  }

  Cart get cart => container.read(cartProvider).requireValue;

  Future<T> db<T>(Future<T> Function() action) async =>
      (await tester.runAsync(action)) as T;

  /// Seperti [db], untuk beberapa perubahan sekaligus selagi layar terbuka.
  /// Layar ikut dijalankan, karena perubahan berikutnya menunggu layar selesai
  /// membaca ulang perubahan sebelumnya.
  Future<void> change(Future<void> Function() action) async {
    var done = false;
    Object? error;
    await tester.runAsync(() async {
      action().catchError((Object e) => error = e).whenComplete(() => done = true);
    });
    while (!done) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump();
    }
    await settle();
    if (error != null) throw error!;
  }
}

/// Kotak satu rasa di grid, misal "Topping Oreo".
Finder tile(String label) => find.byWidgetPredicate((w) =>
    w is FlavorTile && w.single.labelOf(w.flavor) == label);

Finder inTile(String label, String text) =>
    find.descendant(of: tile(label), matching: find.text(text));

InkWell inkOf(WidgetTester tester, String label) => tester.widget<InkWell>(
    find.descendant(of: tile(label), matching: find.byType(InkWell)));

/// Tombol berisi [text] bisa ditekan.
bool isEnabled(WidgetTester tester, String text) => tester
    .widget<ButtonStyleButton>(find.ancestor(
        of: find.text(text),
        matching: find.byWidgetPredicate((w) => w is ButtonStyleButton)))
    .enabled;

/// Tombol ikon atau kotak rasa paket dengan keterangan [tooltip] bisa ditekan.
bool tooltipEnabled(WidgetTester tester, String tooltip) {
  final icon = find.ancestor(
      of: find.byTooltip(tooltip), matching: find.byType(IconButton));
  if (icon.evaluate().isNotEmpty) {
    return tester.widget<IconButton>(icon).onPressed != null;
  }
  return tester
          .widget<InkWell>(find.descendant(
              of: find.byTooltip(tooltip), matching: find.byType(InkWell)))
          .onTap !=
      null;
}

/// Kartu stok induk di atas layar kasir, dengan sisa [left].
Finder stockCard(String name, int left) => find.byWidgetPredicate(
    (w) => w is StockCard && w.level.name == name && w.left == left);

/// Keterangan dan jumlah di layar pembayaran, misal ('Kurang', 2000).
Finder amountBox(String label, int amount) => find.ancestor(
    of: find.text(label),
    matching: find.ancestor(
        of: find.text(formatRupiah(amount)),
        matching: find.byType(MergeSemantics)));

String pay(int amount) => 'Bayar ${formatRupiah(amount)}';

extension ShopMenu on TestShop {
  /// Mengubah harga satu rasa, misal "Klasik Original".
  Future<void> setPrice(String flavor, int price) =>
      editFlavor(flavor, price: price);

  /// Mengubah rasa; yang tidak diisi tetap. [to]: nama lengkap sub kategori.
  Future<void> editFlavor(String flavor, {int? price, String? to}) {
    final old = flavors[flavor]!;
    return menu.updateFlavor(
        actor: owner,
        flavorId: old.id,
        subcategoryId: to == null ? old.productId : products[to]!.id,
        name: old.name,
        price: price ?? old.price,
        color: old.color);
  }
}
