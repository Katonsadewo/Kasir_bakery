import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/core/widgets/flavor_image.dart';
import 'package:kasir_donat/core/widgets/stock_ring_image.dart';
import 'package:kasir_donat/domain/flavor_shape.dart';
import 'package:kasir_donat/features/cashier/bundle_box.dart';
import 'package:kasir_donat/features/cashier/bundle_picker_screen.dart';
import 'package:kasir_donat/features/cashier/cash_keypad.dart';
import 'package:kasir_donat/features/cashier/cashier_tabs.dart';
import 'package:kasir_donat/features/cashier/receipt_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'widget_helpers.dart';

/// Tulisan di layar yang terpotong atau katanya dipenggal di tengah.
List<String> clippedTexts(WidgetTester tester) => [
      for (final paragraph
          in tester.allRenderObjects.whereType<RenderParagraph>())
        if (paragraph.didExceedMaxLines ||
            paragraph.getMinIntrinsicWidth(double.infinity) >
                paragraph.size.width + 0.5 ||
            (!paragraph.softWrap &&
                paragraph.getMaxIntrinsicWidth(double.infinity) >
                    paragraph.size.width + 0.5))
          paragraph.text.toPlainText(),
    ];

Future<void> addCategories(TestShop shop, int count) async {
  for (var i = 1; i <= count; i++) {
    final name = 'Menu $i';
    await shop.menu.addCategory(
        actor: shop.owner, name: name, shape: FlavorShape.other);
    await shop.readMenu();
    await shop.menu.addFlavor(
        actor: shop.owner,
        subcategoryId: shop.products[name]!.id,
        name: 'Original',
        price: 5000,
        color: 0xFFF2B93B);
  }
  await shop.readMenu();
}

/// Menggulir layar pilih rasa paket sampai [finder] ada.
Future<void> scrollPickerTo(WidgetTester tester, Finder finder) =>
    tester.scrollUntilVisible(finder, 100,
        scrollable: find
            .descendant(
                of: find.byType(BundlePickerScreen),
                matching: find.byType(Scrollable))
            .first);

void main() {
  for (final (size, scale) in [
    (phone, 1.0),
    (phone, 1.3),
    (const Size(390, 844), 1.0),
    (tablet, 1.0),
    (tablet, 1.3),
    (const Size(800, 1280), 1.3),
  ]) {
    testWidgets('tidak ada tulisan terpotong di $size, huruf $scale kali',
        (tester) async {
      await loadAppFonts();
      final app = await AppTester.start(tester,
          stock: {'Donat': 12, 'Bomboloni': 3},
          size: size,
          textScale: scale,
          arrange: (shop) async {
        await shop.addSaltbread(stock: 1);
        await shop.markSoldOut('Topping Oreo');
      });
      void check(String place) =>
          expect(clippedTexts(tester), isEmpty, reason: place);

      await app.openCashier();
      for (final tab in [
        'Klasik',
        'Topping',
        'Bomboloni',
        'Saltbread',
        'Paket'
      ]) {
        await app.openTab(tab);
        check(tab);
      }
      await app.openTab('Saltbread');
      await app.tap(tile('Saltbread Original'));
      check('semua sudah di pesanan');

      await app.openTab('Paket');
      await app.tapText('Paket Mix Donat');
      check('pilih rasa, kosong');
      for (final name in ['Klasik Original', 'Topping Chocomaltine']) {
        final flavor = find.byTooltip('Tambah $name');
        await scrollPickerTo(tester, flavor);
        check('pilih rasa, $name');
        for (var i = 0; i < 3; i++) {
          await app.tap(flavor);
        }
      }
      check('pilih rasa, lengkap');
      await app.tapText('Tambah ke pesanan · ${formatRupiah(40000)}');

      final isPhone = size.width < 720;
      if (isPhone) await app.tapText('Lihat pesanan');
      check('pesanan');
      await app.tap(find.text(pay(55000)).last);
      check('tunai');
      await app.tapText('QRIS');
      check('QRIS');
      await app.tapText('Tunai');
      await app.tapText('100.000');
      check('kembalian');
      await app.tapText('Selesai');
      expect(find.byType(ReceiptScreen), findsOneWidget);
      check('struk');
      await app.close();
    });
  }

  testWidgets('12 kategori: semua tab terjangkau dan tab aktif terlihat',
      (tester) async {
    await loadAppFonts();
    final app = await AppTester.start(tester,
        stock: {'Donat': 5}, arrange: (shop) => addCategories(shop, 10));
    await app.openCashier();
    Finder tab(String label) => find.descendant(
        of: find.byType(CashierTabs), matching: find.text(label));
    Rect rectOf(String label) => tester.getRect(tab(label));
    void expectVisible(String label) {
      expect(rectOf(label).left, greaterThanOrEqualTo(0), reason: label);
      expect(rectOf(label).right, lessThanOrEqualTo(360), reason: label);
      expect(tab(label).hitTestable(), findsOneWidget, reason: label);
    }

    // Satu baris, dan terlihat masih ada lagi di kanan.
    expect(rectOf('Klasik').top, rectOf('Menu 10').top);
    final more = find.descendant(
        of: find.byType(CashierTabs), matching: find.byIcon(Icons.chevron_right));
    expect(more, findsOneWidget);
    expect(tab('Menu 10').hitTestable(), findsNothing);

    await app.openTab('Menu 10');
    expectVisible('Menu 10');
    expect(find.text('Menu 10'), findsNWidgets(2));
    // Menggeser isi layar ikut menggeser tabnya.
    for (final label in ['Menu 9', 'Menu 8', 'Menu 7', 'Menu 6']) {
      await tester.fling(find.byType(TabBarView), const Offset(200, 0), 1500);
      await app.settle();
      expectVisible(label);
    }
    await app.openTab('Paket');
    expectVisible('Paket');
    expect(more, findsNothing);
    await app.close();
  });

  testWidgets('sampai 6 tab tampil semua tanpa digeser', (tester) async {
    await loadAppFonts();
    final app = await AppTester.start(tester,
        stock: {'Donat': 5}, arrange: (shop) => addCategories(shop, 2));
    await app.openCashier();
    for (final label in
        tester.widget<CashierTabs>(find.byType(CashierTabs)).labels) {
      expect(
          find
              .descendant(
                  of: find.byType(CashierTabs), matching: find.text(label))
              .hitTestable(),
          findsOneWidget);
    }
    await app.close();
  });

  testWidgets('cincin mengikuti sisa, bentuknya mengikuti kategori',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 4, 'Bomboloni': 2});
    await app.openCashier();
    StockRingImage ring(String name, int left) =>
        tester.widget(find.descendant(
            of: stockCard(name, left), matching: find.byType(StockRingImage)));
    expect(ring('Donat', 4).fill, 1);
    expect(ring('Donat', 4).shape, FlavorShape.donut);
    expect(ring('Bomboloni', 2).shape, FlavorShape.filled);
    await app.tap(tile('Klasik Original'));
    expect(ring('Donat', 3).fill, 0.75);
    // Angkanya selalu tertulis di sebelahnya.
    expect(find.text('3 sisa'), findsOneWidget);
    expect(find.text('2 sisa'), findsOneWidget);
    expect(find.bySemanticsLabel('Sisa Donat 3'), findsOneWidget);
    await app.close();
  });

  testWidgets('setiap bentuk gambar bisa dibuat', (tester) async {
    await tester.pumpWidget(Row(
      textDirection: TextDirection.ltr,
      children: [
        for (final shape in FlavorShape.values) ...[
          FlavorImage(shape: shape, color: 0xFFFFFFFF),
          StockRingImage(fill: 0, shape: shape),
          StockRingImage(fill: 1, shape: shape),
        ],
      ],
    ));
    expect(tester.takeException(), isNull);
  });

  group('Tombol angka', () {
    int type(String keys) => keys.split(' ').fold(0, typeCash);

    test('nol di depan, 000, dan hapus', () {
      expect(type('0 0 5'), 5);
      expect(type('000'), 0);
      expect(type('5 0 000'), 50000);
      expect(eraseCash(50000), 5000);
      expect(eraseCash(5), 0);
      expect(eraseCash(0), 0);
    });

    test('melebihi batas tidak mengubah apa pun', () {
      expect(type('9 9 9 9 9 9 9 9'), maxCash);
      expect(typeCash(maxCash, '0'), maxCash);
      expect(typeCash(100000, '000'), 100000);
      expect(typeCash(10000, '000'), 10000000);
    });

    testWidgets('kurang, pas, kembalian, uang cepat, dan keyboard fisik',
        (tester) async {
      final app = await AppTester.start(tester, stock: {'Donat': 5});
      await app.openCashier();
      await app.tap(tile('Klasik Original'));
      await app.tapText(pay(6000));
      expect(amountBox('Kurang', 6000), findsOneWidget);
      expect(isEnabled(tester, 'Selesai'), isFalse);
      // Semua tombol dan Selesai terlihat sekaligus di HP terkecil.
      for (final key in ['1', '5', '9', '000', '0']) {
        expect(
            find
                .descendant(
                    of: find.byType(CashKeypad), matching: find.text(key))
                .hitTestable(),
            findsOneWidget);
      }
      for (final key in find
          .descendant(
              of: find.byType(CashKeypad),
              matching: find.byType(OutlinedButton))
          .evaluate()) {
        expect(key.size!.height, greaterThanOrEqualTo(48));
      }

      await app.pressKeys(['0', '6', '000']);
      expect(amountBox('Kembalian', 0), findsOneWidget);
      expect(isEnabled(tester, 'Selesai'), isTrue);
      await app.tap(find.bySemanticsLabel('Hapus satu angka'));
      expect(amountBox('Uang diterima', 600), findsOneWidget);
      expect(amountBox('Kurang', 5400), findsOneWidget);

      await app.tapText('Uang pas');
      expect(amountBox('Uang diterima', 6000), findsNWidgets(1));
      await app.tapText('10.000');
      expect(amountBox('Kembalian', 4000), findsOneWidget);

      await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await app.settle();
      expect(amountBox('Uang diterima', 10005), findsOneWidget);
      await app.close();
    });
  });

  testWidgets('kotak paket: isi berulang, jenis lengkap, lalu dikeluarkan',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Donat': 20}, size: const Size(390, 1200));
    await app.openCashier();
    await app.openTab('Paket');
    await app.tapText('Paket Mix Donat');
    Finder inBox(String text) => find.descendant(
        of: find.byType(BundleBox), matching: find.text(text));
    Finder inside(String name) => find.byTooltip('Keluarkan $name');
    expect(inBox('Klasik'), findsNWidgets(3));
    expect(inBox('Topping'), findsNWidgets(3));

    for (var i = 0; i < 3; i++) {
      await app.tap(find.byTooltip('Tambah Klasik Original'));
    }
    expect(inside('Klasik Original'), findsNWidgets(3));
    expect(inBox('Klasik'), findsNothing);
    expect(find.text('Lengkap, 3 dari 3'), findsOneWidget);
    expect(find.text('0 dari 3'), findsOneWidget);
    // Jumlah rasa yang sama tetap terlihat di kotak rasanya.
    expect(
        find.descendant(
            of: find.byTooltip('Tambah Klasik Original'),
            matching: find.text('3')),
        findsOneWidget);
    // Jenis yang lengkap tidak disebut habis.
    expect(tooltipEnabled(tester, 'Tambah Klasik Gula halus'), isFalse);
    expect(find.text('Stok habis'), findsNothing);
    expect(
        find.bySemanticsLabel(RegExp(
            r'Tambah Klasik Gula halus, isi Klasik sudah lengkap')),
        findsOneWidget);

    await app.tap(inside('Klasik Original').first);
    expect(inside('Klasik Original'), findsNWidgets(2));
    expect(inBox('Klasik'), findsOneWidget);
    expect(find.text('2 dari 3'), findsOneWidget);
    expect(isEnabled(tester, 'Pilih 4 lagi'), isFalse);
    await app.close();
  });
}
