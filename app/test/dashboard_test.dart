import 'dart:ui' show Size;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show NavigationRail, Scrollable;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/main.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/models/ringkasan.dart';
import 'package:utomo_mobile/providers.dart';
import 'package:utomo_mobile/ui/grafik.dart' show KartuAngka;

Pesanan _p(
  String id,
  DateTime tgl,
  PesananStatus s, {
  double total = 100,
  int tahap = 0,
  bool siap = false,
  DateTime? terkirim,
}) => Pesanan(
  id: id,
  customerId: 'c',
  customerNama: 'Toko $id',
  salesId: 's',
  tanggal: tgl,
  status: s,
  total: total,
  tahapSetuju: tahap,
  siapAt: siap ? tgl : null,
  terkirimAt: terkirim,
);

Future<void> _buka(WidgetTester t, String tombol, Size size) async {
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
  await t.ensureVisible(find.text(tombol));
  await t.tap(find.text(tombol));
  await t.pumpAndSettle();
}

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));

  group('RingkasanPesanan', () {
    final now = DateTime(2026, 12, 10);

    test('omzet dihitung saat terkirim, dibanding bulan lalu pada tanggal yang sama', () {
      final r = RingkasanPesanan.hitung([
        _p(
          'a',
          DateTime(2026, 12, 2),
          PesananStatus.disetujui,
          total: 300,
          terkirim: DateTime(2026, 12, 4),
        ),
        _p(
          'b',
          DateTime(2026, 11, 5),
          PesananStatus.disetujui,
          total: 200,
          terkirim: DateTime(2026, 11, 6),
        ),
        _p(
          'c',
          DateTime(2026, 11, 20),
          PesananStatus.disetujui,
          total: 900,
          terkirim: DateTime(2026, 11, 25),
        ),
        _p('d', DateTime(2026, 12, 3), PesananStatus.disetujui, total: 500),
        _p('e', DateTime(2026, 12, 3), PesananStatus.dibatalkan, total: 700),
      ], now);
      expect(r.omzetBulanIni, 300, reason: 'd belum terkirim, e dibatalkan');
      expect(r.terkirimBulanIni, 1);
      expect(r.disetujuiBulanIni, 2, reason: 'pesanan masuk: a dan d');
      expect(r.nilaiMasukBulanIni, 800);
      expect(r.omzetBulanLaluSepadan, 200, reason: 'tanggal 25 belum terjadi');
      expect(r.perubahanPersen, 50);
      expect(r.tren.last.omzet, 300);
      expect(r.tren.length, bulanTren);
      expect(
        r.tren[bulanTren - 2].omzet,
        1100,
        reason: 'bulan lalu penuh di tren',
      );
      expect(r.perluDisiapkan.map((p) => p.id), ['d']);
    });

    test('pembatalan yang menunggu keputusan terdaftar', () {
      final menunggu = _p('x', DateTime(2026, 12, 3), PesananStatus.disetujui)
          .copyWith(
            pembatalan: PembatalanPesanan(
              alasan: 'Customer batal',
              diajukanOleh: 'u1',
              peran: UserRole.sales,
              waktu: DateTime(2026, 12, 9),
            ),
          );
      final r = RingkasanPesanan.hitung([menunggu], now);
      expect(r.menungguBatal.single.id, 'x');
      expect(menunggu.giliranPutusBatal, UserRole.branchManager);
    });

    test('tanpa pembanding tidak ada persen; menunggu per tingkat; macet', () {
      final r = RingkasanPesanan.hitung([
        _p('a', DateTime(2026, 12, 9), PesananStatus.diajukan),
        _p('b', DateTime(2026, 12, 1), PesananStatus.diajukan, tahap: 1),
        _p('c', DateTime(2026, 12, 8), PesananStatus.disetujui),
        _p('d', DateTime(2026, 12, 8), PesananStatus.ditolak),
      ], now);
      expect(r.perubahanPersen, isNull);
      expect(r.menunggu, [1, 1, 0]);
      expect(r.macet.map((p) => p.id), ['b']);
      expect(r.perluDisiapkan.map((p) => p.id), ['c']);
      expect(r.persenDisetujui, 50);
    });
  });

  for (final (tombol, wajib, tidak) in [
    (
      'Masuk sebagai Supervisor',
      ['Perlu perhatian', 'Kinerja sales'],
      ['Kinerja cabang', 'Tim per supervisor', 'Perbandingan cabang'],
    ),
    (
      'Masuk sebagai Branch Manager (BM)',
      [
        'Perlu perhatian',
        'Tim per supervisor',
        'Gudang dan pengiriman',
        'Kinerja sales',
        'Kinerja cabang',
      ],
      ['Perbandingan cabang'],
    ),
    (
      'Masuk sebagai Regional Manager (RM)',
      ['Perlu perhatian', 'Perbandingan cabang', 'Kinerja cabang'],
      ['Tim per supervisor', 'Gudang dan pengiriman'],
    ),
    (
      'Masuk sebagai Owner',
      [
        'Perlu perhatian',
        'Perbandingan cabang',
        'Gudang dan pengiriman',
        'Kinerja cabang',
      ],
      ['Tim per supervisor'],
    ),
  ]) {
    for (final size in [const Size(360, 740), const Size(1200, 900)]) {
      for (final (tombol, wajib) in [
        ('Masuk sebagai Sales', ['Omzet terkirim per bulan', 'Alur pesanan']),
        ('Masuk sebagai Inventory', ['Antrean gudang']),
        ('Masuk sebagai Kurir', ['Tujuan pengiriman Anda']),
      ]) {
        for (final size in [const Size(360, 740), const Size(1200, 900)]) {
          testWidgets(
            'Beranda peran operasional: $tombol punya grafik, ${size.width.toInt()} px',
            (t) async {
              await _buka(t, tombol, size);
              for (final judul in wajib) {
                await t.scrollUntilVisible(
                  find.text(judul),
                  200,
                  scrollable: find.byType(Scrollable).first,
                );
                expect(find.text(judul), findsOneWidget);
              }
            },
          );
        }
      }

      testWidgets(
        '$tombol: ringkasan sesuai jenjang, ${size.width.toInt()} px',
        (t) async {
          await _buka(t, tombol, size);
          final scroll = find.byType(Scrollable).first;
          for (final judul in wajib) {
            await t.scrollUntilVisible(
              find.text(judul),
              300,
              scrollable: scroll,
            );
            expect(find.text(judul), findsOneWidget, reason: judul);
          }
          for (final judul in tidak) {
            expect(find.text(judul), findsNothing, reason: judul);
          }
        },
      );
    }
  }

  for (final tombol in [
    'Masuk sebagai Owner',
    'Masuk sebagai Regional Manager (RM)',
  ]) {
    testWidgets(
      '$tombol: Omzet per cabang satu kartu per kantor, sentuh menyaring',
      (t) async {
        t.view.physicalSize = const Size(1200, 900);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final repo = DemoRepository(contoh: true, banyakCabang: true);
        await t.pumpWidget(
          ProviderScope(
            overrides: [repositoryProvider.overrideWithValue(repo)],
            child: const UtomoApp(),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.text(tombol));
        await t.pumpAndSettle();
        final scroll = find.byType(Scrollable).first;
        await t.scrollUntilVisible(
          find.text('Omzet per cabang'),
          300,
          scrollable: scroll,
        );
        final kartu = find.ancestor(
          of: find.text('Cirebon'),
          matching: find.byType(KartuAngka),
        );
        expect(kartu, findsOneWidget, reason: 'satu kartu untuk Cirebon');
        await t.dragUntilVisible(kartu, scroll, const Offset(0, -100));
        await t.pumpAndSettle();
        await t.tap(kartu);
        await t.pumpAndSettle();
        expect(
          find.text('Omzet per cabang'),
          findsNothing,
          reason: 'sudah disaring',
        );
      },
    );
  }

  testWidgets(
    'RM punya menu Analisa, tujuan ketukan Kinerja cabang dan sales',
    (t) async {
      await _buka(
        t,
        'Masuk sebagai Regional Manager (RM)',
        const Size(1200, 900),
      );
      expect(
        find.descendant(
          of: find.byType(NavigationRail),
          matching: find.text('Analisa'),
        ),
        findsOneWidget,
      );
    },
  );
}
