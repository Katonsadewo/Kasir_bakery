import 'package:flutter/foundation.dart'
    show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

/// Semua warna aplikasi, dari docs/desain/PANDUAN.md. Layar tidak menulis kode
/// warna sendiri; satu-satunya warna lain adalah warna rasa dari database.
abstract final class AppColors {
  /// Teks utama, juga di atas semua pink. Putih di atas pink tidak terbaca.
  static const ink = Color(0xFF3A1426);

  /// Teks keterangan di latar terang.
  static const muted = Color(0xFF7A5565);

  /// Teks keterangan di atas pink.
  static const onPinkMuted = Color(0xFF5E2A42);

  static const pink = Color(0xFFFFB3CB);
  static const pinkStrong = Color(0xFFFFCADB);
  static const pinkSoft = Color(0xFFFFE4ED);

  /// Angka jumlah di kotak rasa dan fokus.
  static const berry = Color(0xFFB01E5B);

  /// Tulisan aksi tambahan, misal "Tambah rasa".
  static const berryInk = Color(0xFF9A1A4F);

  /// Cincin stok dan garis kotak terpilih, bukan untuk teks.
  static const ring = Color(0xFFE06A95);

  static const background = Color(0xFFFFF9FB);
  static const surface = Color(0xFFFFFFFF);

  static const line = Color(0xFFF3DCE4);
  static const lineSoft = Color(0xFFF8E8EE);
  static const lineButton = Color(0xFFF0CBD8);
  static const lineStrong = Color(0xFFE8A5BD);
  static const lineDashed = Color(0xFFC9698D);

  static const warnBg = Color(0xFFFFF0D6);
  static const warnInk = Color(0xFF6E3C00);
  static const okBg = Color(0xFFDDF3EC);
  static const okInk = Color(0xFF07503F);

  /// Merah tua kejinggaan, supaya jelas beda dari pink dan berry.
  static const error = Color(0xFFA3180B);
  static const errorBg = Color(0xFFFFE5DC);

  /// Tombol mati: pucat, tetapi tulisannya tetap terbaca.
  static const disabledBg = Color(0xFFF1E6EA);
  static const disabledInk = Color(0xFF6B4356);

  /// Kotak rasa yang tidak bisa dipilih.
  static const tileOff = Color(0xFFF7F1F3);

  /// Tempat di kotak paket yang sudah terisi.
  static const slot = Color(0xFFFFF1F6);

  /// Di belakang dialog dan lembar bawah.
  static const scrim = Color(0x733A1426);

  // Adonan gambar rasa; olesannya memakai warna rasa.
  static const dough = Color(0xFFD9A066);
  static const bun = Color(0xFFE8B87A);
  static const bread = Color(0xFFE2B27A);
  static const crust = Color(0xFFB87F42);
  static const cream = Color(0xFFFBE7AE);

  /// Garis tepi gambar rasa, supaya warna terang tetap terlihat.
  static const doughLine = Color(0xFF8F5C2B);
}

/// Gaya tombol selain bawaan tema.
abstract final class AppButtons {
  /// Tombol utama selebar layar.
  static final main = FilledButton.styleFrom(
    minimumSize: const Size.fromHeight(60),
    shape: _rounded(18),
    textStyle: _style(18, FontWeight.w800),
  );

  /// Tombol kedua (FilledButton).
  static final second = FilledButton.styleFrom(
    backgroundColor: AppColors.pinkSoft,
    foregroundColor: AppColors.ink,
  );

  /// Tombol kedua setinggi [main].
  static final secondLarge = second.merge(main);
}

/// Semua angka sama lebar, supaya tidak bergeser saat berubah.
const _tabular = [FontFeature.tabularFigures()];

TextStyle _style(double size, FontWeight weight, [double height = 1.3]) =>
    TextStyle(
      fontFamily: 'PlusJakartaSans',
      fontFeatures: _tabular,
      fontSize: size,
      fontWeight: weight,
      height: height,
      letterSpacing: 0,
      color: AppColors.ink,
    );

final _text = TextTheme(
  displayLarge: _style(42, FontWeight.w800, 1.2),
  displayMedium: _style(40, FontWeight.w800, 1.2),
  displaySmall: _style(34, FontWeight.w800, 1.2),
  headlineLarge: _style(28, FontWeight.w800, 1.25),
  headlineMedium: _style(24, FontWeight.w800, 1.25),
  headlineSmall: _style(22, FontWeight.w800, 1.3),
  titleLarge: _style(20, FontWeight.w800),
  titleMedium: _style(16, FontWeight.w700),
  titleSmall: _style(15, FontWeight.w700),
  bodyLarge: _style(16, FontWeight.w600, 1.35),
  bodyMedium: _style(15, FontWeight.w500, 1.35),
  bodySmall: _style(13, FontWeight.w500, 1.35),
  labelLarge: _style(15, FontWeight.w700),
  labelMedium: _style(14, FontWeight.w700),
  labelSmall: _style(13, FontWeight.w700),
);

RoundedRectangleBorder _rounded(double radius,
        [BorderSide side = BorderSide.none]) =>
    RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius), side: side);

const _scheme = ColorScheme(
  brightness: Brightness.light,
  // Primary dipakai Material untuk tulisan dan tanda kecil, jadi harus gelap.
  // Pink untuk tombol diatur per komponen di bawah.
  primary: AppColors.berry,
  onPrimary: AppColors.surface,
  primaryContainer: AppColors.pinkSoft,
  onPrimaryContainer: AppColors.ink,
  secondary: AppColors.berryInk,
  onSecondary: AppColors.surface,
  secondaryContainer: AppColors.pink,
  onSecondaryContainer: AppColors.ink,
  tertiary: AppColors.warnInk,
  onTertiary: AppColors.surface,
  tertiaryContainer: AppColors.warnBg,
  onTertiaryContainer: AppColors.warnInk,
  error: AppColors.error,
  onError: AppColors.surface,
  errorContainer: AppColors.errorBg,
  onErrorContainer: AppColors.error,
  surface: AppColors.background,
  onSurface: AppColors.ink,
  onSurfaceVariant: AppColors.muted,
  surfaceContainerLowest: AppColors.surface,
  surfaceContainerLow: AppColors.surface,
  surfaceContainer: AppColors.surface,
  surfaceContainerHigh: AppColors.surface,
  surfaceContainerHighest: AppColors.pinkSoft,
  surfaceTint: Colors.transparent,
  outline: AppColors.lineStrong,
  outlineVariant: AppColors.line,
  shadow: AppColors.ink,
  scrim: AppColors.scrim,
  inverseSurface: AppColors.ink,
  onInverseSurface: AppColors.surface,
  inversePrimary: AppColors.pink,
);

/// [on] saat mati, terpilih, atau keadaan lain; selain itu [other].
WidgetStateProperty<T> _when<T>(WidgetState state, T on, T other) =>
    WidgetStateProperty.resolveWith((s) => s.contains(state) ? on : other);

/// Garis fokus berry untuk keyboard fisik; selain itu [normal].
WidgetStateProperty<BorderSide?> _focusSide([BorderSide? normal]) =>
    _when(WidgetState.focused,
        const BorderSide(color: AppColors.berry, width: 3), normal);

final _overlay = WidgetStatePropertyAll(AppColors.ink.withValues(alpha: 0.08));

OutlineInputBorder _field(Color color, [double width = 1.5]) =>
    OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: BorderSide(color: color, width: width),
    );

final appTheme = ThemeData(
  useMaterial3: true,
  colorScheme: _scheme,
  fontFamily: 'PlusJakartaSans',
  textTheme: _text,
  scaffoldBackgroundColor: AppColors.background,
  splashFactory: InkSparkle.splashFactory,
  focusColor: AppColors.pinkSoft,
  disabledColor: AppColors.disabledInk,
  iconTheme: const IconThemeData(color: AppColors.ink),
  appBarTheme: AppBarTheme(
    backgroundColor: AppColors.background,
    foregroundColor: AppColors.ink,
    elevation: 0,
    scrolledUnderElevation: 0,
    centerTitle: false,
    titleSpacing: 4,
    titleTextStyle: _text.titleLarge,
  ),
  actionIconTheme: ActionIconThemeData(
    backButtonIconBuilder: (_) =>
        const Icon(Icons.arrow_back_ios_new, size: 20),
  ),
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      backgroundColor: AppColors.pink,
      foregroundColor: AppColors.ink,
      disabledBackgroundColor: AppColors.disabledBg,
      disabledForegroundColor: AppColors.disabledInk,
      minimumSize: const Size(64, 48),
      shape: _rounded(16),
      textStyle: _text.labelLarge,
      elevation: 0,
    ).copyWith(overlayColor: _overlay, side: _focusSide()),
  ),
  outlinedButtonTheme: OutlinedButtonThemeData(
    style: OutlinedButton.styleFrom(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.ink,
      disabledForegroundColor: AppColors.disabledInk,
      minimumSize: const Size(64, 48),
      shape: _rounded(16),
      textStyle: _text.labelLarge,
    ).copyWith(
      overlayColor: _overlay,
      side: _focusSide(
          const BorderSide(color: AppColors.lineStrong, width: 1.5)),
    ),
  ),
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      foregroundColor: AppColors.berryInk,
      disabledForegroundColor: AppColors.disabledInk,
      minimumSize: const Size(48, 48),
      shape: _rounded(16),
      textStyle: _text.labelLarge,
    ).copyWith(side: _focusSide()),
  ),
  iconButtonTheme: IconButtonThemeData(
    style: IconButton.styleFrom(
      foregroundColor: AppColors.ink,
      disabledForegroundColor: AppColors.lineStrong,
    ).copyWith(side: _focusSide()),
  ),
  segmentedButtonTheme: SegmentedButtonThemeData(
    style: ButtonStyle(
      backgroundColor: _when(
          WidgetState.selected, AppColors.pink, AppColors.surface),
      foregroundColor: _when(
          WidgetState.disabled, AppColors.disabledInk, AppColors.ink),
      side: const WidgetStatePropertyAll(
          BorderSide(color: AppColors.lineStrong, width: 1.5)),
      textStyle: WidgetStatePropertyAll(_text.labelMedium),
      overlayColor: _overlay,
    ),
  ),
  cardTheme: CardThemeData(
    color: AppColors.surface,
    elevation: 0,
    shape: _rounded(20, const BorderSide(color: AppColors.line, width: 1.5)),
  ),
  inputDecorationTheme: InputDecorationThemeData(
    filled: true,
    fillColor: WidgetStateColor.resolveWith((s) =>
        s.contains(WidgetState.disabled)
            ? AppColors.disabledBg
            : AppColors.surface),
    labelStyle: _text.bodyMedium?.copyWith(color: AppColors.muted),
    floatingLabelStyle: WidgetStateTextStyle.resolveWith((s) =>
        _text.labelLarge!.copyWith(
            color: s.contains(WidgetState.error)
                ? AppColors.error
                : s.contains(WidgetState.focused)
                    ? AppColors.berryInk
                    : AppColors.muted)),
    hintStyle: _text.bodyMedium?.copyWith(color: AppColors.muted),
    helperStyle: _text.bodySmall?.copyWith(color: AppColors.muted),
    errorStyle: _text.bodySmall?.copyWith(color: AppColors.error),
    border: _field(AppColors.lineStrong),
    enabledBorder: _field(AppColors.lineStrong),
    disabledBorder: _field(AppColors.line),
    focusedBorder: _field(AppColors.berry, 3),
    errorBorder: _field(AppColors.error),
    focusedErrorBorder: _field(AppColors.error, 3),
  ),
  chipTheme: ChipThemeData(
    backgroundColor: AppColors.surface,
    selectedColor: AppColors.pink,
    labelStyle: _text.labelMedium,
    checkmarkColor: AppColors.ink,
    side: const BorderSide(color: AppColors.lineButton, width: 1.5),
    shape: const StadiumBorder(),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
  ),
  listTileTheme: ListTileThemeData(
    iconColor: AppColors.ink,
    textColor: AppColors.ink,
    titleTextStyle: _text.bodyLarge,
    subtitleTextStyle: _text.bodyMedium?.copyWith(color: AppColors.muted),
  ),
  dividerTheme: const DividerThemeData(color: AppColors.line, thickness: 1.5),
  dialogTheme: DialogThemeData(
    backgroundColor: AppColors.surface,
    barrierColor: AppColors.scrim,
    elevation: 0,
    shape: _rounded(24),
    titleTextStyle: _text.titleLarge,
    contentTextStyle: _text.bodyMedium,
  ),
  bottomSheetTheme: const BottomSheetThemeData(
    backgroundColor: AppColors.surface,
    modalBackgroundColor: AppColors.surface,
    modalBarrierColor: AppColors.scrim,
    elevation: 0,
    modalElevation: 0,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
  ),
  snackBarTheme: SnackBarThemeData(
    backgroundColor: AppColors.ink,
    contentTextStyle: _text.bodyMedium?.copyWith(color: AppColors.surface),
    actionTextColor: AppColors.pink,
  ),
  popupMenuTheme: PopupMenuThemeData(
    color: AppColors.surface,
    elevation: 0,
    shape:
        _rounded(16, const BorderSide(color: AppColors.lineStrong, width: 1.5)),
    labelTextStyle: WidgetStateProperty.resolveWith((s) =>
        s.contains(WidgetState.disabled)
            ? _text.bodyLarge?.copyWith(color: AppColors.muted)
            : _text.bodyLarge),
  ),
  tabBarTheme: TabBarThemeData(
    labelColor: AppColors.ink,
    unselectedLabelColor: AppColors.ink,
    labelStyle: _text.labelLarge,
    unselectedLabelStyle: _text.labelLarge,
    indicatorSize: TabBarIndicatorSize.tab,
    indicator: ShapeDecoration(color: AppColors.pink, shape: _rounded(24)),
    splashBorderRadius: BorderRadius.circular(24),
    dividerColor: Colors.transparent,
    overlayColor: _overlay,
  ),
  datePickerTheme: DatePickerThemeData(
    backgroundColor: AppColors.surface,
    headerBackgroundColor: AppColors.pinkStrong,
    headerForegroundColor: AppColors.ink,
    // Dua tanggal sebaris harus muat di HP dengan huruf besar.
    rangePickerHeaderHeadlineStyle: _text.titleMedium,
    shape: _rounded(24),
    dayBackgroundColor: _when(WidgetState.selected, AppColors.pink, null),
    dayForegroundColor: WidgetStateProperty.resolveWith((s) =>
        s.contains(WidgetState.disabled) ? AppColors.muted : AppColors.ink),
    todayBackgroundColor: _when(WidgetState.selected, AppColors.pink, null),
    todayForegroundColor: const WidgetStatePropertyAll(AppColors.ink),
    todayBorder: const BorderSide(color: AppColors.berry, width: 1.5),
  ),
  tooltipTheme: TooltipThemeData(
    decoration: BoxDecoration(
        color: AppColors.ink, borderRadius: BorderRadius.circular(8)),
    textStyle: _text.bodySmall?.copyWith(color: AppColors.surface),
  ),
  progressIndicatorTheme:
      const ProgressIndicatorThemeData(color: AppColors.berry),
  textSelectionTheme: const TextSelectionThemeData(
    cursorColor: AppColors.berry,
    selectionColor: AppColors.pinkStrong,
    selectionHandleColor: AppColors.berry,
  ),
);

/// Lisensi huruf yang ikut dibagikan bersama aplikasi.
void registerFontLicenses() {
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const ['Plus Jakarta Sans'],
        await rootBundle.loadString('assets/fonts/PlusJakartaSans_OFL.txt'));
    yield LicenseEntryWithLineBreaks(const ['Roboto'],
        await rootBundle.loadString('assets/fonts/Roboto_LICENSE.txt'));
  });
}
