import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart'
    show FilledButton, NavigationRail, Scrollable, Slider;
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/data/lokasi_aman.dart';
import 'package:utomo_mobile/main.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/providers.dart';
import 'package:utomo_mobile/ui/gagal_kirim.dart';

Future<void> _masuk(WidgetTester t, String peran, Size size) async {
  t.view.physicalSize = size;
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
  await t.ensureVisible(find.text('Masuk sebagai $peran'));
  await t.tap(find.text('Masuk sebagai $peran'));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() {
    initializeDateFormatting('id_ID');
    lokasiUji = () async => LokasiAman(
      posisi: LatLng(-7.388, 109.364),
      akurasi: 10,
      waktu: DateTime.now(),
    );
    ambilFotoBukti = () async => Uint8List.fromList(const [1, 2, 3]);
  });

  for (final lebar in [320.0, 1024.0]) {
    testWidgets(
      'Kurir: tujuan dengan pengajuan pulang menunggu sales, ${lebar.toInt()} px',
      (t) async {
        await _masuk(t, 'Kurir', Size(lebar, 1800));
        await t.tap(find.text('Pengiriman').last);
        await t.pumpAndSettle();
        await t.tap(find.textContaining('3 tujuan'));
        await t.pumpAndSettle();
        expect(find.textContaining('Menunggu keputusan sales'), findsOneWidget);
        expect(find.textContaining('Percobaan 3: Toko tutup'), findsOneWidget);
        // Tujuan yang pengajuannya menunggu tidak bisa ditandai terkirim; tujuan lain bisa.
        final tombol = t.widgetList<FilledButton>(
          find.widgetWithText(FilledButton, 'Terkirim'),
        );
        expect(tombol.where((b) => b.onPressed == null), hasLength(1));
        expect(tombol.where((b) => b.onPressed != null), hasLength(1));
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('Kurir: catat percobaan lewat lembar, lalu hitungan naik', (
    t,
  ) async {
    await _masuk(t, 'Kurir', const Size(480, 900));
    await t.tap(find.text('Pengiriman').last);
    await t.pumpAndSettle();
    await t.tap(find.textContaining('3 tujuan'));
    await t.pumpAndSettle();
    await t.scrollUntilVisible(
      find.text('Gagal kirim').first,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await t.drag(find.byType(Scrollable).first, const Offset(0, -150));
    await t.pumpAndSettle();
    await t.tap(find.text('Gagal kirim').first);
    await t.pumpAndSettle();
    final simpan = find.widgetWithText(FilledButton, 'Simpan percobaan');
    expect(
      t.widget<FilledButton>(simpan).onPressed,
      isNull,
      reason: 'belum ada alasan dan foto',
    );
    await t.tap(find.text('Customer menolak barang'));
    await t.tap(find.text('Ambil foto'));
    await t.pumpAndSettle();
    await t.tap(simpan);
    await t.pumpAndSettle();
    expect(find.textContaining('Percobaan gagal 1 dari 3'), findsOneWidget);
    expect(
      find.textContaining('Percobaan 1: Customer menolak barang'),
      findsOneWidget,
    );
  });

  testWidgets('Owner melihat pengajuan pulang dan memutuskan tunda', (t) async {
    await _masuk(t, 'Owner', const Size(1200, 900));
    expect(
      find.textContaining('1 pengajuan pulang perlu keputusan'),
      findsOneWidget,
    );
    await t.tap(find.textContaining('mengajukan pulang'));
    await t.pumpAndSettle();
    expect(find.text('Bukti percobaan'), findsOneWidget);
    expect(find.text('Tolak, kurir coba sekali lagi (sisa 2)'), findsOneWidget);
    await t.tap(find.text('Tunda dan jadwalkan ulang'));
    await t.pumpAndSettle();
    expect(
      find.textContaining('pengajuan pulang perlu keputusan'),
      findsNothing,
    );
  });

  testWidgets('Pengajuan pulang Owner ikut filter kantor', (t) async {
    await _masuk(t, 'Owner', const Size(1200, 900));
    final c = ProviderScope.containerOf(t.element(find.byType(UtomoApp)));
    c.read(cabangFilterProvider.notifier).pilih('mlg');
    await t.pumpAndSettle();
    expect(
      find.textContaining('pengajuan pulang perlu keputusan'),
      findsNothing,
    );
    c.read(cabangFilterProvider.notifier).pilih('pbg');
    await t.pumpAndSettle();
    expect(
      find.textContaining('1 pengajuan pulang perlu keputusan'),
      findsOneWidget,
    );
  });

  testWidgets('BM mengatur batas jawab pulang dari tab Kelola', (t) async {
    await _masuk(t, 'Branch Manager (BM)', const Size(1200, 900));
    await t.tap(
      find.descendant(
        of: find.byType(NavigationRail),
        matching: find.text('Kelola'),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Batas jawab pulang'));
    await t.pumpAndSettle();
    expect(find.text('3 jam'), findsWidgets);
    await t.tapAt(t.getTopLeft(find.byType(Slider)) + const Offset(2, 24));
    await t.pumpAndSettle();
    expect(find.text('1 jam'), findsWidgets);
    await t.tap(find.text('Simpan'));
    await t.pumpAndSettle();
    expect(find.text('Batas jawab pengajuan pulang: 1 jam'), findsOneWidget);
  });
}
