import 'package:material_ui/material_ui.dart';

import '../models/models.dart';

const merek = Color(0xFFB3261E); // merah atap; ganti sesuai identitas klien

ThemeData buildTheme() => ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: merek),
      useMaterial3: true,
      visualDensity: VisualDensity.adaptivePlatformDensity,
    );

Color warnaKategori(Kategori k) => switch (k) {
      Kategori.tokoBangunan => const Color(0xFF1E88E5),
      Kategori.distributor => const Color(0xFF6A1B9A),
      Kategori.subdistributor => const Color(0xFF8E24AA),
      Kategori.aplikator => const Color(0xFF00897B),
      Kategori.kontraktor => const Color(0xFFF57C00),
      Kategori.proyek => const Color(0xFF6D4C41),
    };

Color warnaStatus(CustomerStatus s) => switch (s) {
      CustomerStatus.aktif => const Color(0xFF2E7D32),
      CustomerStatus.pasif => const Color(0xFF757575),
      CustomerStatus.prospek => const Color(0xFFF9A825),
      CustomerStatus.belumTergarap => const Color(0xFFC62828),
    };

Color warnaPenetrasi(StatusPenetrasi s) => switch (s) {
      StatusPenetrasi.tergarap => const Color(0xFF2E7D32),
      StatusPenetrasi.berkembang => const Color(0xFFF9A825),
      StatusPenetrasi.belumTergarap => const Color(0xFFC62828),
      StatusPenetrasi.tanpaPotensi => const Color(0xFF757575),
    };
