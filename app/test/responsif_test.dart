import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;
import 'package:intl/date_symbol_data_local.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/main.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/providers.dart';

/// Beranda tiap peran dibuka di berbagai lebar layar dan ukuran teks. Overflow dan
/// pengecualian layout membuat tes gagal; yang diperiksa hanya itu, bukan estetika.
void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  const ukuran = [
    ('ponsel kecil', Size(320, 640), 1.0),
    ('ponsel', Size(390, 844), 1.0),
    ('ponsel teks besar', Size(360, 740), 1.5),
    ('tablet tegak', Size(768, 1024), 1.0),
    ('laptop', Size(1280, 800), 1.0),
    ('layar lebar', Size(1920, 1080), 1.0),
  ];

  for (final role in UserRole.values) {
    for (final (nama, size, skalaTeks) in ukuran) {
      testWidgets('Beranda ${role.label}: $nama ${size.width.toInt()} px', (
        t,
      ) async {
        t.view.physicalSize = size;
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = skalaTeks;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpWidget(
          ProviderScope(
            overrides: [
              repositoryProvider.overrideWithValue(
                DemoRepository(contoh: true),
              ),
            ],
            child: const UtomoApp(),
          ),
        );
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Masuk sebagai ${role.label}'));
        await t.tap(find.text('Masuk sebagai ${role.label}'));
        await t.pumpAndSettle();
        // Gulir sampai bawah supaya seluruh bagian terbangun dan ikut diperiksa.
        final daftar = find.byType(Scrollable).first;
        for (var i = 0; i < 12; i++) {
          await t.drag(daftar, const Offset(0, -500), warnIfMissed: false);
          await t.pumpAndSettle();
        }
        expect(t.takeException(), isNull);
      });
    }
  }
}
