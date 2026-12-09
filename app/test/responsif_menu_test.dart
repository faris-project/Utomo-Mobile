import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart'
    show MaterialApp, NavigationRail, Scaffold, Scrollable, SizedBox, TabBar;
import 'package:utomo_mobile/ui/komponen.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/main.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/providers.dart';

/// Setiap menu tiap peran dibuka di lebar tablet dan PC. Hanya overflow dan pengecualian
/// layout yang diperiksa, bukan estetika.
void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  const ukuran = [
    Size(768, 1024),
    Size(1024, 768),
    Size(1280, 800),
    Size(1920, 1080),
  ];

  for (final role in UserRole.values) {
    for (final size in ukuran) {
      testWidgets(
        'Menu ${role.label}: ${size.width.toInt()}x${size.height.toInt()}',
        (t) async {
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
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
          final rail = tester(t);
          final n = rail.destinations.length;
          for (var i = 0; i < n; i++) {
            final label =
                (rail.destinations[i].label as dynamic).data as String;
            await t.tap(
              find.descendant(
                of: find.byType(NavigationRail),
                matching: find.text(label),
              ),
            );
            await t.pumpAndSettle();
            final daftar = find.byType(Scrollable);
            if (daftar.evaluate().isNotEmpty) {
              for (var k = 0; k < 6; k++) {
                await t.drag(
                  daftar.first,
                  const Offset(0, -600),
                  warnIfMissed: false,
                );
                await t.pumpAndSettle();
              }
            }
            expect(t.takeException(), isNull, reason: 'menu $label');
          }
        },
      );
    }
  }

  testWidgets('Analisa Owner di 1920 px: tab tidak membentang selebar layar', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          repositoryProvider.overrideWithValue(DemoRepository(contoh: true)),
        ],
        child: const UtomoApp(),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Masuk sebagai Owner'));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Analisa'),
      ),
    );
    await t.pumpAndSettle();
    expect(t.getSize(find.byType(TabBar)).width, lessThanOrEqualTo(900));
  });

  testWidgets('Bilah aksi bawah di 1920 px sejajar kolom isi 640 px', (
    t,
  ) async {
    t.view.physicalSize = const Size(1920, 1080);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          bottomNavigationBar: BarAksiBawah(child: SizedBox(height: 40)),
        ),
      ),
    );
    expect(t.getSize(find.byType(SizedBox).last).width, lessThanOrEqualTo(640));
  });
}

NavigationRail tester(WidgetTester t) =>
    t.widget<NavigationRail>(find.byType(NavigationRail));
