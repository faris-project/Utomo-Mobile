import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart' show Scrollable;
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/main.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/providers.dart';

Pesanan _p(String id, String cust, int hariLalu, {double qty = 100}) => Pesanan(
  id: id,
  customerId: cust,
  customerNama: cust == 'c1' ? 'Toko Terlambat' : 'Toko Aman',
  salesId: 's1',
  salesNama: 'Sales Satu',
  tanggal: DateTime.now().subtract(Duration(days: hariLalu)),
  status: PesananStatus.disetujui,
  total: 1000000,
  items: [
    PesananItem(
      produkId: 'p1',
      produkNama: 'Genteng Metal',
      satuan: 'lembar',
      qty: qty,
      harga: 10000,
    ),
  ],
);

Customer _c(String id, String nama) => Customer(
  id: id,
  cabangId: 'cab',
  nama: nama,
  kategori: Kategori.values.first,
  status: CustomerStatus.aktif,
  salesId: 's1',
  whatsapp: '0812345678',
);

Future<void> _buka(WidgetTester t, String peran, Size size) async {
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [
        repositoryProvider.overrideWithValue(DemoRepository(contoh: true)),
        customersProvider.overrideWith(
          (ref) async => [_c('c1', 'Toko Terlambat'), _c('c2', 'Toko Aman')],
        ),
        pesananProvider.overrideWith(
          (ref) async => [
            // c1 order tiap 10 hari, terakhir 40 hari lalu: terlambat.
            _p('a', 'c1', 60),
            _p('b', 'c1', 50),
            _p('c', 'c1', 40),
            // c2 order tiap 10 hari, terakhir 3 hari lalu: sesuai kebiasaan.
            _p('d', 'c2', 23),
            _p('e', 'c2', 13),
            _p('f', 'c2', 3),
          ],
        ),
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
  setUpAll(() => initializeDateFormatting('id_ID'));

  for (final peran in ['Sales', 'Supervisor', 'Branch Manager (BM)']) {
    testWidgets('$peran: kartu retensi di Beranda membuka halaman Retensi', (
      t,
    ) async {
      await _buka(t, peran, const Size(1200, 900));
      await t.scrollUntilVisible(
        find.text('Retensi customer'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Terlambat order'), findsOneWidget);
      await t.ensureVisible(find.text('Terlambat order'));
      await t.pumpAndSettle();
      await t.tap(find.text('Terlambat order'));
      await t.pumpAndSettle();
      // Pindah ke menu Customer, tampilan Retensi, kelompok Terlambat.
      expect(find.textContaining('1 customer perlu dihubungi'), findsOneWidget);
      expect(find.text('Toko Terlambat'), findsOneWidget);
      expect(find.text('Toko Aman'), findsNothing);
    });
  }

  testWidgets('Sales: ketuk customer membuka daftar belanja dan pesan ulang', (
    t,
  ) async {
    await _buka(t, 'Sales', const Size(1200, 900));
    await t.tap(find.text('Customer').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Retensi'));
    await t.pumpAndSettle();
    // Bawaan: yang perlu dihubungi saja.
    expect(find.text('Toko Terlambat'), findsOneWidget);
    expect(find.text('Toko Aman'), findsNothing);

    await t.tap(find.text('Toko Terlambat'));
    await t.pumpAndSettle();
    expect(find.text('Daftar belanja'), findsOneWidget);
    expect(find.text('Terlambat order'), findsWidgets);
    expect(find.text('Genteng Metal'), findsOneWidget);
    expect(find.textContaining('biasa 100 lembar'), findsOneWidget);
    expect(find.textContaining('lewat 30 hari'), findsWidgets);
    expect(find.text('Hubungi lewat WhatsApp'), findsOneWidget);
    expect(find.text('Pesan ulang'), findsOneWidget);

    await t.tap(find.text('Pesan ulang'));
    await t.pumpAndSettle();
    expect(
      find.text('100'),
      findsWidgets,
      reason: 'jumlah biasa terisi di form',
    );
  });

  testWidgets(
    'Retensi: pilih Semua menampilkan customer yang sesuai kebiasaan',
    (t) async {
      await _buka(t, 'Supervisor', const Size(1200, 900));
      await t.tap(find.text('Customer').last);
      await t.pumpAndSettle();
      await t.tap(find.text('Retensi'));
      await t.pumpAndSettle();
      await t.ensureVisible(find.textContaining('Semua 2'));
      await t.tap(find.textContaining('Semua 2'));
      await t.pumpAndSettle();
      expect(find.text('Toko Aman'), findsOneWidget);
      expect(find.text('Sesuai kebiasaan'), findsWidgets);
    },
  );

  for (final lebar in [320.0, 390.0, 768.0]) {
    testWidgets(
      'Retensi dan daftar belanja tanpa overflow di ${lebar.toInt()} px',
      (t) async {
        await _buka(t, 'Sales', Size(lebar, 800));
        await t.tap(find.text('Customer').last);
        await t.pumpAndSettle();
        await t.tap(find.text('Retensi'));
        await t.pumpAndSettle();
        await t.tap(find.text('Toko Terlambat'));
        await t.pumpAndSettle();
        expect(find.text('Daftar belanja'), findsOneWidget);
        expect(t.takeException(), isNull);
      },
    );
  }
}
