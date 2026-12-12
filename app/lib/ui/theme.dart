import 'package:material_ui/material_ui.dart';

import '../models/models.dart';

/// Palet: merah logo Utomodeck sebagai satu-satunya warna merek, hitam-putih untuk teks dan
/// permukaan, dan empat warna makna. Hal buruk memakai merah tua (bukan merah merek) supaya
/// tidak tertukar dengan tombol utama. Semua warna lolos kontras 4,5:1 terhadap putih.
const merek = Color(0xFFDD232E);
const teksUtama = Color(0xFF1A1A1A);
const warnaBaik = Color(0xFF2E7D32);
const warnaPerhatian = Color(0xFF9A5B00);
const warnaBuruk = Color(0xFF8E1B1B);
const warnaNetral = Color(0xFF616161);

/// Batang perbandingan: abu sedang, supaya merah tetap khusus untuk aksi dan hal buruk.
const warnaBatang = Color(0xFF8A9096);

const _garis = Color(0xFFE3E6EA);
const _isian = Color(0xFFF1F3F5);

/// Latar halaman abu sangat muda supaya kartu putih terangkat tanpa bayangan; merek tipis
/// dipakai untuk penanda aktif (tab, chip), satu-satunya aksen di luar tombol utama.
const latarHalaman = Color(0xFFF6F7F9);
const merekMuda = Color(0xFFFDECEE);

/// Kartu angka utama: gelap hangat, supaya satu angka terpenting terbaca lebih dulu.
const permukaanGelap = Color(0xFF17181C);

const _radius = 14.0;
final _bentuk = RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(_radius),
);

/// Skala teks: judul halaman 22, judul bagian 16, isi 14, keterangan 12. Radius 12 untuk
/// kontrol, 16 untuk kartu, 20 untuk dialog dan lembar bawah.
ThemeData buildTheme() {
  final skema = ColorScheme.fromSeed(seedColor: merek).copyWith(
    primary: merek,
    onPrimary: Colors.white,
    onSurface: teksUtama,
    surface: Colors.white,
    surfaceTint: Colors.transparent,
    error: warnaBuruk,
    outlineVariant: _garis,
  );
  final base = ThemeData(
    colorScheme: skema,
    useMaterial3: true,
    fontFamily: 'Inter',
  );
  final t = base.textTheme;
  return base.copyWith(
    scaffoldBackgroundColor: latarHalaman,
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {
        TargetPlatform.android: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.iOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.linux: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.macOS: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.windows: FadeForwardsPageTransitionsBuilder(),
        TargetPlatform.fuchsia: FadeForwardsPageTransitionsBuilder(),
      },
    ),
    splashFactory: InkSparkle.splashFactory,
    visualDensity: VisualDensity.adaptivePlatformDensity,
    textTheme: t.copyWith(
      headlineSmall: t.headlineSmall?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w600,
      ),
      titleLarge: t.titleLarge?.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      ),
      titleMedium: t.titleMedium?.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w600,
      ),
      titleSmall: t.titleSmall?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
      bodyLarge: t.bodyLarge?.copyWith(fontSize: 14),
      bodyMedium: t.bodyMedium?.copyWith(fontSize: 14),
      bodySmall: t.bodySmall?.copyWith(fontSize: 12, color: warnaNetral),
      labelLarge: t.labelLarge?.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
      ),
      labelMedium: t.labelMedium?.copyWith(fontSize: 12, color: warnaNetral),
      labelSmall: t.labelSmall?.copyWith(fontSize: 12, color: warnaNetral),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: latarHalaman,
      foregroundColor: skema.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: t.titleLarge?.copyWith(
        fontSize: 22,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
        color: skema.onSurface,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 68,
      indicatorColor: merekMuda,
      indicatorShape: const StadiumBorder(),
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? merek : warnaNetral,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          fontWeight: s.contains(WidgetState.selected)
              ? FontWeight.w700
              : FontWeight.w400,
          color: s.contains(WidgetState.selected) ? teksUtama : warnaNetral,
        ),
      ),
    ),
    navigationRailTheme: const NavigationRailThemeData(
      backgroundColor: Colors.white,
      indicatorColor: merekMuda,
      selectedIconTheme: IconThemeData(color: merek),
      unselectedIconTheme: IconThemeData(color: warnaNetral),
      selectedLabelTextStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: teksUtama,
      ),
      unselectedLabelTextStyle: TextStyle(fontSize: 12, color: warnaNetral),
    ),
    tabBarTheme: TabBarThemeData(
      labelColor: teksUtama,
      unselectedLabelColor: warnaNetral,
      indicatorColor: merek,
      indicatorSize: TabBarIndicatorSize.label,
      dividerColor: _garis,
      overlayColor: WidgetStatePropertyAll(merek.withValues(alpha: 0.06)),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0.5,
      shadowColor: const Color(0x1F1B2A3A),
      margin: EdgeInsets.zero,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: _garis),
      ),
    ),
    dividerTheme: const DividerThemeData(color: _garis, thickness: 1, space: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: _isian,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(_radius),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(_radius),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(_radius),
        borderSide: const BorderSide(color: merek, width: 1.5),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(_radius),
        borderSide: const BorderSide(color: warnaBuruk),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(_radius),
        borderSide: const BorderSide(color: warnaBuruk, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: _bentuk,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 44),
        shape: _bentuk,
        side: const BorderSide(color: _garis),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(64, 44),
        shape: _bentuk,
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(
        minimumSize: const Size(44, 44),
        shape: _bentuk,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: merekMuda,
      side: const BorderSide(color: _garis),
      shape: _bentuk,
      labelStyle: t.bodyMedium,
      showCheckmark: false,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      // Di layar lebar lembar bawah tidak membentang selebar layar; di ponsel tak berpengaruh.
      constraints: BoxConstraints(maxWidth: 640),
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_radius),
        side: const BorderSide(color: _garis),
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: _bentuk,
      backgroundColor: permukaanGelap,
      contentTextStyle: const TextStyle(color: Colors.white, fontSize: 14),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      color: merek,
      linearMinHeight: 4,
      borderRadius: BorderRadius.circular(2),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? Colors.white : null,
      ),
      trackColor: WidgetStateProperty.resolveWith(
        (s) => s.contains(WidgetState.selected) ? merek : null,
      ),
    ),
  );
}

Color warnaStatus(CustomerStatus s) => switch (s) {
  CustomerStatus.aktif => warnaBaik,
  CustomerStatus.pasif => warnaNetral,
  CustomerStatus.prospek => warnaPerhatian,
  CustomerStatus.belumTergarap => warnaBuruk,
};

Color warnaPenetrasi(StatusPenetrasi s) => switch (s) {
  StatusPenetrasi.tergarap => warnaBaik,
  StatusPenetrasi.berkembang => warnaPerhatian,
  StatusPenetrasi.belumTergarap => warnaBuruk,
  StatusPenetrasi.tanpaPotensi => warnaNetral,
};

Color warnaPesanan(PesananStatus s) => switch (s) {
  PesananStatus.draft => warnaNetral,
  PesananStatus.diajukan => warnaPerhatian,
  PesananStatus.disetujui => warnaBaik,
  PesananStatus.ditolak => warnaBuruk,
  PesananStatus.dibatalkan => warnaNetral,
};
