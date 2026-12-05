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

const _garis = Color(0xFFDADDE0);
const _isian = Color(0xFFF1F3F4);

const _radius = 8.0;
final _bentuk = RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(_radius),
);

/// Skala teks: judul halaman 20, judul bagian 16, isi 14, keterangan 12.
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
  final base = ThemeData(colorScheme: skema, useMaterial3: true);
  final t = base.textTheme;
  return base.copyWith(
    scaffoldBackgroundColor: Colors.white,
    visualDensity: VisualDensity.adaptivePlatformDensity,
    textTheme: t.copyWith(
      headlineSmall: t.headlineSmall?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w600,
      ),
      titleLarge: t.titleLarge?.copyWith(
        fontSize: 20,
        fontWeight: FontWeight.w600,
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
      backgroundColor: Colors.white,
      foregroundColor: skema.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: t.titleLarge?.copyWith(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: skema.onSurface,
      ),
      shape: const Border(bottom: BorderSide(color: _garis)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      height: 64,
      indicatorColor: _isian,
      iconTheme: WidgetStateProperty.resolveWith(
        (s) => IconThemeData(
          color: s.contains(WidgetState.selected) ? teksUtama : warnaNetral,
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
      indicatorColor: _isian,
      selectedIconTheme: IconThemeData(color: teksUtama),
      unselectedIconTheme: IconThemeData(color: warnaNetral),
      selectedLabelTextStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w700,
        color: teksUtama,
      ),
      unselectedLabelTextStyle: TextStyle(fontSize: 12, color: warnaNetral),
    ),
    tabBarTheme: const TabBarThemeData(
      labelColor: teksUtama,
      unselectedLabelColor: warnaNetral,
      indicatorColor: teksUtama,
      dividerColor: _garis,
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(_radius),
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
        minimumSize: const Size(64, 44),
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
      selectedColor: merek.withValues(alpha: 0.12),
      side: const BorderSide(color: _garis),
      shape: _bentuk,
      labelStyle: t.bodyMedium,
      showCheckmark: false,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      showDragHandle: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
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
