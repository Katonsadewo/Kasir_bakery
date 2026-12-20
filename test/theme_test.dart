import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kasir_donat/core/theme.dart';
import 'package:material_ui/material_ui.dart';

double contrast(Color a, Color b) {
  final (la, lb) = (a.computeLuminance(), b.computeLuminance());
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('tulisan terbaca di semua latar yang dipakai', () {
    const pairs = {
      'ink di pink': (AppColors.ink, AppColors.pink),
      'ink di pink kuat': (AppColors.ink, AppColors.pinkStrong),
      'ink di pink muda': (AppColors.ink, AppColors.pinkSoft),
      'ink di latar': (AppColors.ink, AppColors.background),
      'ink di isi kotak': (AppColors.ink, AppColors.slot),
      'keterangan di latar': (AppColors.muted, AppColors.background),
      'keterangan di kotak mati': (AppColors.muted, AppColors.tileOff),
      'keterangan di pink muda': (AppColors.onPinkMuted, AppColors.pinkSoft),
      'keterangan di pink kuat': (AppColors.onPinkMuted, AppColors.pinkStrong),
      'tombol mati': (AppColors.disabledInk, AppColors.disabledBg),
      'tombol garis mati': (AppColors.disabledInk, AppColors.surface),
      'aksi teks': (AppColors.berryInk, AppColors.background),
      'berry di latar': (AppColors.berry, AppColors.background),
      'lencana jumlah': (AppColors.surface, AppColors.berry),
      'label habis': (AppColors.surface, AppColors.ink),
      'peringatan': (AppColors.warnInk, AppColors.warnBg),
      'berhasil': (AppColors.okInk, AppColors.okBg),
      'lengkap di latar': (AppColors.okInk, AppColors.background),
      'kesalahan': (AppColors.error, AppColors.errorBg),
      'kesalahan di latar': (AppColors.error, AppColors.background),
      'kesalahan di kotak mati': (AppColors.error, AppColors.tileOff),
      'stok habis di pink muda': (AppColors.error, AppColors.pinkSoft),
      'aksi di snackbar': (AppColors.pink, AppColors.ink),
    };
    for (final MapEntry(:key, value: (text, back)) in pairs.entries) {
      expect(contrast(text, back), greaterThanOrEqualTo(4.5), reason: key);
    }
  });

  test('tombol pink bertulisan ink, juga saat ditekan dan fokus', () {
    final button = appTheme.filledButtonTheme.style!;
    final segmented = appTheme.segmentedButtonTheme.style!;
    for (final state in [
      <WidgetState>{},
      for (final s in [
        WidgetState.pressed,
        WidgetState.focused,
        WidgetState.hovered,
        WidgetState.selected,
      ])
        {s},
    ]) {
      expect(button.backgroundColor!.resolve(state), AppColors.pink);
      expect(button.foregroundColor!.resolve(state), AppColors.ink);
      expect(segmented.foregroundColor!.resolve(state), AppColors.ink);
    }
    expect(button.foregroundColor!.resolve({WidgetState.disabled}),
        AppColors.disabledInk);
  });

  test('semua huruf minimal 13 dan angkanya sama lebar', () {
    final t = appTheme.textTheme;
    for (final style in [
      t.displayLarge, t.displayMedium, t.displaySmall, //
      t.headlineLarge, t.headlineMedium, t.headlineSmall,
      t.titleLarge, t.titleMedium, t.titleSmall,
      t.bodyLarge, t.bodyMedium, t.bodySmall,
      t.labelLarge, t.labelMedium, t.labelSmall,
    ]) {
      expect(style!.fontSize, greaterThanOrEqualTo(13));
      expect(style.fontFamily, 'PlusJakartaSans');
      expect(style.fontFeatures, contains(const FontFeature.tabularFigures()));
    }
  });

  test('kode warna hanya ada di file tema', () {
    final literal = RegExp(r'\bColor(\.from\w+)?\(\s*0x|\bColors\.(?!transparent\b)'
        r'|Color\.from(ARGB|RGBO)\(|\b0x[fF]{2}[0-9a-fA-F]{6}\b');
    // Warna rasa adalah data, dan PDF tidak memakai tema aplikasi.
    const allowed = [
      'lib/core/theme.dart',
      'lib/domain/menu.dart',
      'lib/data/',
    ];
    final found = [
      for (final file in Directory('lib')
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart')))
        if (!allowed.any(file.path.startsWith))
          for (final (i, line) in file.readAsLinesSync().indexed)
            if (literal.hasMatch(line)) '${file.path}:${i + 1} $line',
    ];
    expect(found, isEmpty);
  });

  test('lisensi huruf terdaftar', () async {
    registerFontLicenses();
    final packages = [
      await for (final license in LicenseRegistry.licenses) ...license.packages,
    ];
    expect(packages, containsAll(['Plus Jakarta Sans', 'Roboto']));
  });
}
