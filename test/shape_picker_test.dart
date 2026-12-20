import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/widgets/flavor_image.dart';
import 'package:kasir_donat/domain/flavor_shape.dart';
import 'package:kasir_donat/features/menu/shape_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'widget_helpers.dart';

void main() {
  Finder option(FlavorShape shape) => find.descendant(
      of: find.byType(ShapePicker), matching: find.text(shape.label));
  FlavorShape chosen(WidgetTester tester) =>
      tester.widget<ShapePicker>(find.byType(ShapePicker)).value;
  Finder field(String label) => find.widgetWithText(TextField, label);

  Future<AppTester> openMenu(WidgetTester tester) async {
    final app = await AppTester.start(tester,
        asOwner: true, size: const Size(390, 844), stock: {'Donat': 5});
    await app.tapText('Menu dan harga');
    return app;
  }

  Future<FlavorShape> saved(AppTester app, String category) => app.db(() async {
        final menu = await app.shop.menu.load();
        return menu.categories
            .firstWhere((c) => c.category.name == category)
            .shape;
      });

  testWidgets('menu lain baru: bentuk dipilih dan tersimpan', (tester) async {
    final app = await openMenu(tester);
    await app.tapText('Tambah menu lain');
    expect(chosen(tester), FlavorShape.other);
    // Setiap pilihan punya pratinjau dan nama.
    for (final shape in FlavorShape.values) {
      expect(option(shape), findsOneWidget);
      expect(
          find.descendant(
              of: find.byType(ShapePicker),
              matching: find.byWidgetPredicate(
                  (w) => w is FlavorImage && w.shape == shape)),
          findsOneWidget);
    }
    await app.type(field('Nama menu'), 'Kue keju');
    await app.tap(option(FlavorShape.cake));
    expect(chosen(tester), FlavorShape.cake);
    await app.tapText('Simpan');
    expect(await saved(app, 'Kue keju'), FlavorShape.cake);
    await app.close();
  });

  testWidgets('sub kategori baru tidak memilih bentuk', (tester) async {
    final app = await openMenu(tester);
    await app.tap(find.byWidgetPredicate((w) =>
        w is Semantics &&
        w.properties.label == 'Tambah sub kategori di Donat'));
    expect(find.byType(ShapePicker), findsNothing);
    await app.close();
  });

  testWidgets('edit kategori: hanya bentuknya yang diganti, kasir ikut berubah',
      (tester) async {
    final app = await openMenu(tester);
    await app.tap(find.byTooltip('Atur kategori Donat'));
    await app.tapText('Edit kategori');
    expect(find.text('Edit kategori'), findsOneWidget);
    expect(chosen(tester), FlavorShape.donut);
    await app.tap(option(FlavorShape.bread));
    await app.tapText('Simpan');
    expect(find.text('Donat tersimpan.'), findsOneWidget);
    expect(await saved(app, 'Donat'), FlavorShape.bread);

    await app.switchTo(app.shop.sari);
    await app.openCashier();
    final image = tester.widget<FlavorImage>(find.descendant(
        of: tile('Klasik Original'), matching: find.byType(FlavorImage)));
    expect(image.shape, FlavorShape.bread);
    await app.close();
  });
}
