import '../../data/providers.dart';

/// Satu tab satuan di layar kasir. Judul jenis tampil bila [showTitles].
class SinglesTab {
  const SinglesTab(this.label, this.singles, {this.showTitles = false});

  final String label;
  final List<SingleWithFlavors> singles;
  final bool showTitles;
}

/// Membagi jenis satuan ke tab. Jenis yang tidak dikenal masuk tab Lainnya
/// supaya tidak hilang dari kasir.
List<SinglesTab> singlesTabsOf(List<SingleWithFlavors> singles) {
  bool isKlasik(SingleWithFlavors s) => s.product.name == 'Donat Klasik';
  bool isTopping(SingleWithFlavors s) => s.product.name == 'Donat Topping';
  bool isBomboloni(SingleWithFlavors s) =>
      s.product.name.startsWith(_bomboloni);

  final others = singles
      .where((s) => !isKlasik(s) && !isTopping(s) && !isBomboloni(s))
      .toList();
  return [
    SinglesTab('Klasik', singles.where(isKlasik).toList()),
    SinglesTab('Topping', singles.where(isTopping).toList()),
    SinglesTab('Bomboloni', singles.where(isBomboloni).toList(),
        showTitles: true),
    if (others.isNotEmpty) SinglesTab('Lainnya', others, showTitles: true),
  ];
}

/// "Bomboloni Classic" -> "Classic"; nama lain tidak berubah.
String groupTitle(String productName) => productName.startsWith('$_bomboloni ')
    ? productName.substring(_bomboloni.length + 1)
    : productName;

const _bomboloni = 'Bomboloni';
