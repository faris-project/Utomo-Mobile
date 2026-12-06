import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show TextField;
import 'package:intl/date_symbol_data_local.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/main.dart';
import 'package:utomo_mobile/providers.dart';

Future<void> _masuk(
  WidgetTester t,
  String peran,
  Size size,
  DemoRepository repo,
) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: const UtomoApp(),
    ),
  );
  await t.pumpAndSettle();
  await t.ensureVisible(find.text('Masuk sebagai $peran'));
  await t.tap(find.text('Masuk sebagai $peran'));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  for (final lebar in [320.0, 768.0, 1280.0]) {
    testWidgets('Stok: cari dan filter kondisi, ${lebar.toInt()} px', (
      t,
    ) async {
      await _masuk(
        t,
        'Inventory',
        Size(lebar, 800),
        DemoRepository(contoh: true),
      );
      await t.tap(find.text('Stok').last);
      await t.pumpAndSettle();
      expect(find.textContaining('Semua '), findsOneWidget);

      await t.enterText(find.byType(TextField), 'zzzz-tidak-ada');
      await t.pumpAndSettle();
      expect(find.text('Tidak ada produk yang cocok'), findsOneWidget);

      await t.enterText(find.byType(TextField), '');
      await t.pumpAndSettle();
      await t.ensureVisible(find.textContaining('Habis '));
      await t.tap(find.textContaining('Habis '));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });

    testWidgets('Pengiriman: filter status, ${lebar.toInt()} px', (t) async {
      await _masuk(
        t,
        'Inventory',
        Size(lebar, 800),
        DemoRepository(contoh: true),
      );
      await t.tap(find.text('Pengiriman').last);
      await t.pumpAndSettle();
      expect(find.textContaining('Semua '), findsOneWidget);
      await t.ensureVisible(find.textContaining('Selesai '));
      await t.tap(find.textContaining('Selesai '));
      await t.pumpAndSettle();
      expect(find.textContaining('belum selesai'), findsNothing);
      expect(t.takeException(), isNull);
    });
  }
}
