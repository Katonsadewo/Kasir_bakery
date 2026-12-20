import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/format.dart';
import 'package:kasir_donat/data/app_database.dart';
import 'package:kasir_donat/data/providers.dart';
import 'package:kasir_donat/features/auth/login_screen.dart';
import 'package:kasir_donat/features/home/home_screen.dart';
import 'package:kasir_donat/features/shifts/close_shift_screen.dart';
import 'package:kasir_donat/features/shifts/shift_closed_screen.dart';
import 'package:kasir_donat/features/stock/stock_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'helpers.dart';
import 'widget_helpers.dart';

void main() {
  /// Baris satu stok.
  Finder stockRow(String name) => find
      .ancestor(of: find.text(name), matching: find.byType(Row))
      .first;

  Finder inputOf(String name) =>
      find.descendant(of: stockRow(name), matching: find.byType(TextField));

  /// Baris stok [name] memuat semua [texts].
  void expectRow(String name, List<String> texts) {
    for (final text in texts) {
      expect(
          find.descendant(
              of: stockRow(name), matching: find.textContaining(text)),
          findsOneWidget,
          reason: '$name: $text');
    }
  }

  testWidgets('stok: tambah produksi lalu koreksi', (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 3}, size: tablet);
    await app.tapText('Stok hari ini');
    expect(find.text('Simpan produksi'), findsNothing);
    expect(isEnabled(tester, 'Selesai'), isTrue);

    await app.type(inputOf('Bomboloni'), '12');
    // Stok berubah selagi mengisi: isian tetap ada.
    await app.db(() => app.shop.produce({'Donat': 1}));
    await app.settle();
    expectRow('Donat', ['Produksi 4 · Terjual 0', 'Sisa 4']);
    expect(find.text('12'), findsOneWidget);

    // Isian produksi tidak ikut pindah ke mode koreksi.
    await app.tapText('Koreksi');
    expect(find.text('12'), findsNothing);
    expect(isEnabled(tester, 'Simpan koreksi'), isFalse);
    await app.tapText('Tambah produksi');
    await app.tapText('Simpan produksi');
    expectRow('Bomboloni', ['Produksi 12 · Terjual 0', 'Sisa 12']);
    expect(isEnabled(tester, 'Selesai'), isTrue);

    await app.tapText('Koreksi');
    await app.type(inputOf('Bomboloni'), '13');
    await app.tapText('Simpan koreksi');
    expect(find.textContaining('terlalu besar'), findsOneWidget);
    expect(find.text('13'), findsOneWidget);
    await app.type(inputOf('Bomboloni'), '2');
    await app.tapText('Simpan koreksi');
    expectRow('Bomboloni', ['Produksi 10 · Terjual 0', 'Sisa 10']);
    await app.close();
  });

  testWidgets('stok: keluar dengan isian belum disimpan ditanya dulu',
      (tester) async {
    final app = await AppTester.start(tester);
    await app.tapText('Stok hari ini');
    await app.type(inputOf('Bomboloni'), '12');
    await tester.binding.handlePopRoute();
    await app.settle();
    await app.tapText('Batal');
    expect(find.text('12'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await app.settle();
    await app.tapText('Keluar');
    expect(find.byType(StockScreen), findsNothing);
    await app.close();
  });

  testWidgets('stok: tombol simpan tetap di atas keyboard', (tester) async {
    final app = await AppTester.start(tester);
    await app.tapText('Stok hari ini');
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await app.type(inputOf('Bomboloni'), '12');
    expect(tester.getBottomLeft(find.text('Simpan produksi')).dy,
        lessThan(phone.height - 300));
    await app.tapText('Simpan produksi');
    expectRow('Bomboloni', ['Produksi 12 · Terjual 0', 'Sisa 12']);
    await app.close();
  });

  Future<void> openShift(AppTester app) async {
    await app.tapText('Buka shift');
    await app.type(find.byType(TextField), '100000');
    await app.tap(find.widgetWithText(FilledButton, 'Buka shift'));
  }

  /// Sisa kemarin [stock], dan belum ada shift hari ini.
  Future<AppTester> startNextDay(WidgetTester tester, Map<String, int> stock,
          {Size size = phone, double textScale = 1}) =>
      AppTester.start(tester,
          openShift: false,
          size: size,
          textScale: textScale, arrange: (shop) async {
        await shop.addSaltbread();
        await shop.produce(stock);
        shop.now = wib(20, 7);
      });

  testWidgets('buka shift semua stok 0: tanpa Lewati, isi produksi dulu',
      (tester) async {
    final app = await AppTester.start(tester, openShift: false);
    expect(find.text('Mulai jualan'), findsNothing);
    await openShift(app);
    expect(find.byType(StockScreen), findsOneWidget);
    expect(find.textContaining('belum ada yang bisa dijual'), findsOneWidget);
    expect(find.text('Lewati'), findsNothing);
    expect(isEnabled(tester, 'Simpan produksi'), isFalse);
    await app.type(inputOf('Donat'), '5');
    await app.tapText('Simpan produksi');
    // Masih bisa mengisi pilihan lain sebelum selesai.
    expect(find.byType(StockScreen), findsOneWidget);
    await app.tapText('Selesai');
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Mulai jualan'), findsOneWidget);
    await app.close();
  });

  testWidgets('buka shift semua stok 0: tetap bisa kembali', (tester) async {
    final app = await AppTester.start(tester, openShift: false);
    await openShift(app);
    await app.back();
    expect(find.text('Mulai jualan'), findsOneWidget);
    await app.close();
  });

  testWidgets('buka shift dengan sisa terbawa: tampil, lalu Lewati',
      (tester) async {
    final app = await startNextDay(
        tester, {'Donat': 7, 'Saltbread Original': 2},
        size: tablet);
    await openShift(app);
    expect(find.textContaining('stok yang masih ada'), findsOneWidget);
    expectRow('Donat', ['Sisa kemarin 7 · Produksi 0', 'Sisa 7']);
    expectRow('Saltbread Original', ['Sisa kemarin 2', 'Sisa 2']);
    await app.tapText('Lewati');
    expect(find.text('Mulai jualan'), findsOneWidget);
    expect(await app.db(() async => (await app.shop.level('Donat')).available),
        7);
    await app.close();
  });

  testWidgets('buka shift: Dibuang lalu produksi dalam satu layar',
      (tester) async {
    final app = await startNextDay(tester, {'Donat': 7}, size: tablet);
    await openShift(app);
    await app.tapText('Dibuang');
    await app.type(inputOf('Donat'), '3');
    await app.tapText('Simpan yang dibuang');
    await app.tapText('Catat');
    await app.tapText('Tambah produksi');
    await app.type(inputOf('Donat'), '10');
    await app.tapText('Simpan produksi');
    expectRow('Donat',
        ['Sisa kemarin 7 · Produksi 10 · Terjual 0 · Dibuang 3', 'Sisa 14']);
    await app.tapText('Selesai');
    expect(find.text('Mulai jualan'), findsOneWidget);
    await app.close();
  });

  testWidgets('100, jual 36, dihitung 63; besok 63 + 50 = 113',
      (tester) async {
    final app = await AppTester.start(tester, openShift: false, size: tablet);
    await openShift(app);
    await app.type(inputOf('Donat'), '100');
    await app.tapText('Simpan produksi');
    await app.tapText('Selesai');
    await app.change(
        () => app.shop.sell([app.shop.single('Topping Oreo', 36)]));

    await app.tapText('Tutup shift');
    await app.type(find.byType(TextField).first, '100000');
    await app.type(inputOf('Donat'), '63');
    await app.tapText('Lanjut');
    await app.tap(find.widgetWithText(FilledButton, 'Tutup shift'));
    expect(find.text('Aplikasi 64 · Dihitung 63'), findsOneWidget);
    expect(find.text('Kurang 1'), findsOneWidget);
    await app.tapText('Selesai');

    app.shop.now = wib(20, 7);
    app.container.invalidate(businessDateProvider);
    await app.settle();
    await openShift(app);
    expectRow('Donat', ['Sisa kemarin 63 · Produksi 0', 'Sisa 63']);
    await app.type(inputOf('Donat'), '50');
    await app.tapText('Simpan produksi');
    expectRow('Donat', ['Sisa kemarin 63 · Produksi 50', 'Sisa 113']);
    await app.tapText('Selesai');
    await app.openCashier();
    expect(find.text('Sisa Donat 113'), findsOneWidget);
    await app.close();
  });

  testWidgets('Dibuang: batal, melebihi sisa ditolak, lalu tersimpan',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 5, 'Bomboloni': 4}, size: tablet);
    await app.tapText('Stok hari ini');
    await app.tapText('Dibuang');
    expect(find.textContaining('basi atau rusak'), findsOneWidget);
    await app.type(inputOf('Donat'), '2');
    await app.type(inputOf('Bomboloni'), '9');
    await app.tapText('Simpan yang dibuang');
    expect(find.textContaining('Donat: 2 pcs'), findsOneWidget);
    expect(find.textContaining('Bomboloni: 9 pcs'), findsOneWidget);
    await app.tapText('Batal');
    expect(await app.db(() => app.shop.audit('discard_stock')), isEmpty);
    expect(find.text('9'), findsOneWidget);

    // Ditolak semuanya, isian utuh.
    await app.tapText('Simpan yang dibuang');
    await app.tapText('Catat');
    expect(find.textContaining('melebihi sisa'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expectRow('Donat', ['Dibuang 0', 'Sisa 5']);

    await app.type(inputOf('Bomboloni'), '4');
    await app.tapText('Simpan yang dibuang');
    await app.tapText('Catat');
    expectRow('Donat', ['Dibuang 2', 'Sisa 3']);
    expectRow('Bomboloni', ['Dibuang 4', 'Sisa 0']);
    expect(await app.db(() => app.shop.audit('discard_stock')), isNotEmpty);
    expect(isEnabled(tester, 'Selesai'), isTrue);
    await app.close();
  });

  testWidgets('isian pilihan lain yang belum disimpan disebut',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 5}, size: tablet);
    await app.tapText('Stok hari ini');
    await app.type(inputOf('Donat'), '6');
    await app.tapText('Dibuang');
    expect(find.text('Isian Tambah produksi belum disimpan.'), findsOneWidget);
    expect(isEnabled(tester, 'Simpan yang dibuang'), isFalse);
    await app.close();
  });

  testWidgets('terkunci di konfirmasi Dibuang dan saat menyimpan',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 5}, size: tablet);
    Future<void> fill() async {
      await app.tapText('Stok hari ini');
      await app.tapText('Dibuang');
      await app.type(inputOf('Donat'), '2');
      await app.tapText('Simpan yang dibuang');
    }

    Future<int> left() =>
        app.db(() async => (await app.shop.level('Donat')).available);

    await fill();
    await app.lock();
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(await left(), 5);

    app.container.read(sessionProvider.notifier).start(app.shop.sari);
    await app.settle();
    await fill();
    await app.tapAndLock(find.text('Catat'));
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.byType(StockScreen), findsNothing);
    expect(tester.takeException(), isNull);
    // Tersimpan utuh atau tidak sama sekali.
    expect(await left(), anyOf(3, 5));
    await app.close();
  });

  testWidgets('menu lain per rasa; sisa rasa pindah dan berhenti tetap tampil',
      (tester) async {
    final app = await AppTester.start(tester, size: tablet,
        arrange: (shop) async {
      await shop.addSaltbread(stock: 4);
      final id = shop.products['Saltbread']!.id;
      await shop.menu.addFlavor(
          actor: shop.owner,
          subcategoryId: id,
          name: 'Keju asin',
          price: 16000,
          color: 0xFFF2B93B);
      await shop.readMenu();
      await shop.produce({'Saltbread Keju asin': 3});
      await shop.menu.setFlavorActive(
          actor: shop.owner,
          flavorId: shop.flavors['Saltbread Keju asin']!.id,
          active: false);
      await shop.editFlavor('Saltbread Original', to: 'Donat Topping');
    });
    await app.tapText('Stok hari ini');
    expect(find.text('Sisa dari rasa yang sudah pindah'), findsOneWidget);
    expect(find.textContaining('sudah memakai stok lain'), findsOneWidget);
    expectRow('Saltbread Keju asin', ['Sisa 3', 'Berhenti dijual']);
    // Donat dan Bomboloni saja yang masih diproduksi.
    expect(find.byType(TextField), findsNWidgets(2));
    await app.tapText('Dibuang');
    expect(find.byType(TextField), findsNWidgets(4));
    await app.close();
  });

  for (final stock in [
    const <String, int>{},
    const {'Donat': 1},
  ]) {
    testWidgets(
        'terkunci saat membuka shift, produksi '
        '${stock.isEmpty ? 'kosong' : 'terisi'}: layar login utuh',
        (tester) async {
      final app =
          await AppTester.start(tester, openShift: false, stock: stock);
      await app.tapText('Buka shift');
      await app.type(find.byType(TextField), '100000');
      await app.tapAndLock(find.widgetWithText(FilledButton, 'Buka shift'));
      expect(find.byType(LoginScreen), findsOneWidget);
      expect(find.byType(StockScreen), findsNothing);

      app.container.read(sessionProvider.notifier).start(app.shop.sari);
      await app.settle();
      expect(find.text('Mulai jualan'), findsOneWidget);
      await app.close();
    });
  }

  testWidgets('beranda pemilik shift dan penanda pesanan', (tester) async {
    final app = await AppTester.start(tester, stock: {'Donat': 1});
    expect(find.text('Stok hari ini'), findsOneWidget);
    expect(find.text('Laporan harian'), findsNothing);
    expect(find.text('Ada pesanan belum dibayar'), findsNothing);
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    await tester.binding.handlePopRoute();
    await app.settle();
    expect(find.text('Ada pesanan belum dibayar'), findsOneWidget);
    expect(find.text('1 pcs · ${formatRupiah(6000)}'), findsOneWidget);
    await app.close();
  });

  testWidgets('beranda owner: tanpa jualan di shift kasir',
      (tester) async {
    final app = await AppTester.start(tester, asOwner: true);
    expect(find.text('Mulai jualan'), findsNothing);
    expect(find.text('Tutup shift'), findsOneWidget);
    expect(find.text('Stok hari ini'), findsOneWidget);
    expect(find.text('Laporan harian'), findsOneWidget);
    await app.close();
  });

  testWidgets('owner menutup shift kasir setelah mengosongkan pesanan',
      (tester) async {
    final app = await AppTester.start(tester, stock: {'Donat': 2});
    await app.openCashier();
    await app.tap(tile('Klasik Original'));
    app.container.read(sessionProvider.notifier).lock();
    await app.settle();
    app.container.read(sessionProvider.notifier).start(app.shop.owner);
    await app.settle();

    await app.tapText('Tutup shift');
    expect(find.textContaining('(1 pcs, ${formatRupiah(6000)})'),
        findsOneWidget);
    expect(find.text('Lanjut'), findsNothing);
    expect(find.byType(TextField), findsNothing);

    await app.tapText('Kosongkan pesanan');
    await app.tapText('Kosongkan');
    await app.type(find.byType(TextField).first, '100000');
    expect(isEnabled(tester, 'Lanjut'), isFalse);
    await app.type(inputOf('Donat'), '2');
    await app.tapText('Lanjut');
    await app.tap(find.widgetWithText(FilledButton, 'Tutup shift'));
    expect(find.byType(CloseShiftScreen), findsNothing);
    expect(find.byType(ShiftClosedScreen), findsOneWidget);
    await app.tapText('Selesai');
    expect(find.text('Belum ada shift'), findsOneWidget);
    await app.close();
  });

  /// Tombol Tersedia / Habis milik rasa pertama bernama [flavor].
  Finder mark(String flavor, String label) => find.descendant(
      of: find
          .ancestor(of: find.text(flavor), matching: find.byType(Wrap))
          .first,
      matching: find.text(label));

  bool isMarked(WidgetTester tester, String flavor) => tester
      .widget<SegmentedButton<bool>>(find.ancestor(
          of: mark(flavor, 'Habis'),
          matching: find.byType(SegmentedButton<bool>)))
      .selected
      .single;

  testWidgets('stok: dua isian, tanda habis tersimpan tanpa mengganggu isian',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 3}, size: const Size(1280, 4000));
    await app.tapText('Stok hari ini');
    expect(find.byType(TextField), findsNWidgets(2));
    await app.type(inputOf('Donat'), '12');
    expect(isMarked(tester, 'Oreo'), isFalse);

    // Ketuk ganda sebelum tersimpan hanya mencatat satu kali.
    await tester.tap(mark('Oreo', 'Habis'));
    await tester.tap(mark('Oreo', 'Habis'));
    await app.settle();
    expect(isMarked(tester, 'Oreo'), isTrue);
    expect(isMarked(tester, 'Keju'), isFalse);
    expect(await app.db(() => app.shop.audit('mark_sold_out')), hasLength(1));
    expect(find.text('12'), findsOneWidget);

    await app.tap(mark('Oreo', 'Tersedia'));
    expect(isMarked(tester, 'Oreo'), isFalse);
    await app.tapText('Simpan produksi');
    expectRow('Donat', ['Produksi 15 · Terjual 0', 'Sisa 15']);
    await app.close();
  });

  testWidgets('stok: hanya mengubah tanda habis, lalu Selesai',
      (tester) async {
    final app = await AppTester.start(tester,
        stock: {'Donat': 3}, size: const Size(1280, 4000));
    await app.tapText('Stok hari ini');
    await app.tap(mark('Oreo', 'Habis'));
    expect(find.text('Tersimpan: Topping Oreo habis hari ini.'),
        findsOneWidget);
    expect(isEnabled(tester, 'Selesai'), isTrue);
    await app.tapText('Selesai');
    expect(find.byType(StockScreen), findsNothing);

    await app.tapText('Stok hari ini');
    expect(isMarked(tester, 'Oreo'), isTrue);
    await app.close();
  });

  testWidgets('stok: tanda gagal disimpan, pesannya tampil', (tester) async {
    final app = await AppTester.start(tester, size: const Size(1280, 4000));
    await app.tapText('Stok hari ini');
    await app.db(() => (app.shop.db.update(app.shop.db.users)
          ..where((t) => t.id.equals(app.shop.sari.id)))
        .write(const UsersCompanion(isActive: Value(false))));
    await app.tap(mark('Oreo', 'Habis'));
    expect(find.byType(SnackBar), findsOneWidget);
    expect(isMarked(tester, 'Oreo'), isFalse);
    await app.close();
  });

  for (final size in [phone, tablet]) {
    testWidgets('stok: teks besar dan target sentuh di $size', (tester) async {
      final app = await AppTester.start(tester,
          stock: {'Donat': 100, 'Bomboloni': 40}, size: size, textScale: 2);
      await app.tapText('Stok hari ini');
      for (final chip in find.byType(ChoiceChip).evaluate()) {
        expect(chip.size!.height, greaterThanOrEqualTo(48));
      }
      await app.tapText('Dibuang');
      await app.reveal(find.text('Donat'));
      await app.type(inputOf('Donat'), '1');
      await app.tapText('Simpan yang dibuang');
      await app.tapText('Catat');
      expectRow('Donat', ['Dibuang 1', 'Sisa 99']);
      // Pesan sukses menutup bagian bawah sebentar.
      await tester.pump(const Duration(seconds: 5));
      await app.settle();
      await tester.scrollUntilVisible(find.text('Pistachio kunafa'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await app.tap(mark('Pistachio kunafa', 'Habis'));
      expect(isMarked(tester, 'Pistachio kunafa'), isTrue);
      expect(tester.getSize(find.byType(SegmentedButton<bool>).last).height,
          greaterThanOrEqualTo(48));
      await app.close();
    });
  }
}
