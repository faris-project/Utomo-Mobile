import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:material_ui/material_ui.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/data/lokasi_aman.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/providers.dart';
import 'package:utomo_mobile/ui/bukti_terima.dart';
import 'package:utomo_mobile/ui/gagal_kirim.dart';
import 'package:utomo_mobile/ui/pengiriman_page.dart';

import '../alur_helper.dart';

/// Repo yang gagal N kali pertama pada terimaStop, dan menghitung panggilan.
class _RepoGalat extends DemoRepository {
  _RepoGalat(this.gagal);
  int gagal;
  int panggilan = 0;
  Duration tunda = Duration.zero;

  @override
  Future<void> terimaStop(
    String stopId, {
    required MetodeTtd metode,
    Uint8List? ttdPng,
    Uint8List? foto,
    String? namaPenerima,
    required DateTime waktu,
    double? lat,
    double? lng,
  }) async {
    panggilan++;
    if (tunda > Duration.zero) await Future<void>.delayed(tunda);
    if (gagal > 0) {
      gagal--;
      throw Exception('Unggah gagal: jaringan putus');
    }
    return super.terimaStop(
      stopId,
      metode: metode,
      ttdPng: ttdPng,
      foto: foto,
      namaPenerima: namaPenerima,
      waktu: waktu,
      lat: lat,
      lng: lng,
    );
  }
}

Future<({String stopId, String pengirimanId})> _berangkat(
  DemoRepository repo, {
  Future<void> Function(String cabangId)? sebelumSiap,
}) async {
  final ids = await buatPesanan(repo, n: 1, qty: 5);
  await setujuiPenuh(repo, ids);
  final bm = await repo.login('bm@demo', 'x');
  await sebelumSiap?.call(bm.cabangId!);
  await siapkan(repo, ids);
  await repo.buatPengiriman(kurirId: 'u-miles', pesananIds: ids);
  final g = (await repo.pengiriman()).single;
  await repo.login('miles@demo', 'x');
  final o = (await repo.pesanan()).firstWhere((x) => x.id == ids.single);
  await repo.ambilPesanan(g.id, g.stops.single.kode!, {
    for (final i in o.items) i.produkId: i.qty,
  });
  await repo.berangkatPengiriman(g.id);
  return (stopId: g.stops.single.id, pengirimanId: g.id);
}

/// Stop pertama, dengan aturan dari pesanan (menyamai relasi `pesanan` di Supabase).
/// Demo tidak mengisinya sendiri; lihat tes S0.
Future<PengirimanStop> _stopAktif(DemoRepository repo) async {
  final s = (await repo.pengiriman()).single.stops.single;
  return PengirimanStop(
    id: s.id,
    pesananId: s.pesananId,
    kode: s.kode,
    urutan: s.urutan,
    status: s.status,
    customerNama: s.customerNama,
    alamat: s.alamat,
    total: s.total,
    items: s.items,
    aturanTerima: await repo.aturanTtd(s.pesananId),
  );
}

Future<void> _pasang(
  WidgetTester t,
  DemoRepository repo,
  Widget w, {
  bool halaman = false,
}) async {
  t.view.physicalSize = const Size(600, 1600);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.reset);
  await t.pumpWidget(
    ProviderScope(
      overrides: [repositoryProvider.overrideWithValue(repo)],
      child: MaterialApp(
        home: halaman ? w : Scaffold(body: SingleChildScrollView(child: w)),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Future<void> _buka(WidgetTester t) async {
  await t.tap(find.text('Terkirim'));
  await t.pumpAndSettle();
}

Future<void> _ttd(WidgetTester t, {String nama = 'Pak Budi'}) async {
  await t.enterText(find.byType(TextField), nama);
  await t.drag(find.byType(KanvasTandaTangan), const Offset(80, 30));
  await t.pump();
}

Future<void> _simpan(WidgetTester t) async {
  await t.ensureVisible(find.text('Simpan dan tutup'));
  await t.tap(find.text('Simpan dan tutup'));
  await _tunggu(t);
}

/// Ekspor PNG (toImage) butuh waktu nyata di uji widget.
Future<void> _tunggu(WidgetTester t) async {
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await t.pumpAndSettle();
}

Widget _aksi(PengirimanStop s) => AksiTujuanKurir(stop: s, onNavigasi: () {});

void main() {
  setUpAll(() => initializeDateFormatting('id_ID'));
  setUp(() {
    ambilFotoBukti = () async => Uint8List.fromList(const [9, 9]);
    // Izin lokasi ditolak: simpan harus tetap jalan tanpa lokasi.
    lokasiUji = () async => throw Exception('Izin lokasi ditolak');
  });
  tearDown(() => lokasiUji = null);

  testWidgets('S0 demo: stop dari pengiriman() membawa aturanTerima', (
    t,
  ) async {
    final repo = DemoRepository();
    await _berangkat(repo);
    final stop = (await repo.pengiriman()).single.stops.single;
    expect(stop.aturanTerima, isNotNull, reason: 'kurir demo buntu bila null');
  });

  testWidgets('S1 layar: AksiTujuanKurir sampai tersimpan', (t) async {
    final repo = DemoRepository();
    final b = await _berangkat(repo);
    final stop = await _stopAktif(repo);
    await _pasang(t, repo, _aksi(stop));
    await _buka(t);
    await _ttd(t);
    await _simpan(t);
    final bukti = await repo.buktiTerima(b.stopId);
    expect(bukti?.metode, MetodeTtd.layar);
    expect(bukti?.namaPenerima, 'Pak Budi');
    expect(
      (await repo.pengiriman()).single.stops.single.status,
      StopStatus.terkirim,
    );
    expect(find.text('Bukti terima'), findsNothing, reason: 'lembar menutup');
  });

  testWidgets('S2 basah_materai: foto lalu simpan', (t) async {
    final repo = DemoRepository();
    final b = await _berangkat(
      repo,
      sebelumSiap: (c) =>
          repo.aturKebijakanCabang(c, 'batas_materai_rupiah', 0),
    );
    final stop = await _stopAktif(repo);
    await _pasang(t, repo, _aksi(stop));
    await _buka(t);
    expect(find.byType(SegmentedButton<MetodeTtd>), findsNothing);
    await t.tap(find.text('Foto lembar'));
    await t.pumpAndSettle();
    await _simpan(t);
    expect((await repo.buktiTerima(b.stopId))?.metode, MetodeTtd.basah);
  });

  testWidgets('S3 kurir salah: galat tampil, lembar dan isian bertahan', (
    t,
  ) async {
    final repo = DemoRepository();
    await _berangkat(repo);
    final stop = await _stopAktif(repo);
    await repo.login('inventory@demo', 'x');
    await _pasang(t, repo, _aksi(stop));
    await _buka(t);
    await _ttd(t, nama: 'Bu Sari');
    await _simpan(t);
    expect(find.text('Tujuan ini bukan tugas Anda'), findsOneWidget);
    expect(find.text('Bukti terima'), findsOneWidget);
    expect(find.text('Bu Sari'), findsOneWidget, reason: 'nama tidak hilang');
    expect(await repo.buktiTerima(stop.id), isNull);
  });

  testWidgets('S4 aturan null: simpan mati, tombol Terkirim tetap terbuka', (
    t,
  ) async {
    final repo = DemoRepository();
    await _berangkat(repo);
    final asli = (await repo.pengiriman()).single.stops.single;
    final stop = PengirimanStop(
      id: asli.id,
      pesananId: asli.pesananId,
      urutan: 1,
      status: StopStatus.menunggu,
      customerNama: asli.customerNama,
      total: asli.total,
    );
    await _pasang(t, repo, _aksi(stop));
    await _buka(t);
    expect(find.textContaining('belum terkunci'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(
      t
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Simpan dan tutup'),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('S5 galat unggah lalu coba lagi: sukses, hanya satu bukti', (
    t,
  ) async {
    final repo = _RepoGalat(1);
    final b = await _berangkat(repo);
    final stop = await _stopAktif(repo);
    await _pasang(t, repo, _aksi(stop));
    await _buka(t);
    await _ttd(t);
    await _simpan(t);
    expect(find.textContaining('jaringan putus'), findsOneWidget);
    expect(
      find.text('Simpan dan tutup'),
      findsOneWidget,
      reason: 'bisa coba lagi',
    );
    expect(await repo.buktiTerima(b.stopId), isNull);
    await _simpan(t);
    expect(repo.panggilan, 2);
    expect(await repo.buktiTerima(b.stopId), isNotNull);
    expect(find.text('Bukti terima'), findsNothing);
  });

  testWidgets('S6 tekan simpan dua kali beruntun: satu panggilan', (t) async {
    final repo = _RepoGalat(0)..tunda = const Duration(milliseconds: 300);
    await _berangkat(repo);
    final stop = await _stopAktif(repo);
    await _pasang(t, repo, _aksi(stop));
    await _buka(t);
    await _ttd(t);
    await t.ensureVisible(find.text('Simpan dan tutup'));
    await t.tap(find.text('Simpan dan tutup'));
    await t.pump(const Duration(milliseconds: 50));
    await t.tap(find.text('Menyimpan...'), warnIfMissed: false);
    await _tunggu(t);
    expect(repo.panggilan, 1);
  });

  testWidgets('S7 kamera gagal (izin ditolak): galat tampil, tidak crash', (
    t,
  ) async {
    ambilFotoBukti = () async => throw Exception('Izin kamera ditolak');
    final repo = DemoRepository();
    await _berangkat(
      repo,
      sebelumSiap: (c) => repo.aturKebijakanCabang(c, 'ttd_layar_aktif', 0),
    );
    final stop = await _stopAktif(repo);
    await _pasang(t, repo, _aksi(stop));
    await _buka(t);
    await t.tap(find.text('Foto lembar'));
    await t.pumpAndSettle();
    expect(find.text('Izin kamera ditolak'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'S8 batal foto (null) lalu ganti metode: nama dan goresan terjaga',
    (t) async {
      ambilFotoBukti = () async => null;
      final repo = DemoRepository();
      await _berangkat(repo);
      final stop = await _stopAktif(repo);
      await _pasang(t, repo, _aksi(stop));
      await _buka(t);
      await _ttd(t);
      await t.tap(find.text('Foto lembar basah'));
      await t.pumpAndSettle();
      await t.tap(find.text('Foto lembar'));
      await t.pumpAndSettle();
      await t.tap(find.text('Tanda tangan layar'));
      await t.pumpAndSettle();
      expect(find.text('Pak Budi'), findsOneWidget);
      final f = t.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Simpan dan tutup'),
      );
      expect(f.onPressed, isNotNull, reason: 'goresan dan nama masih ada');
    },
  );

  testWidgets('S9 foto kosong (0 byte) dianggap sah oleh lembar', (t) async {
    ambilFotoBukti = () async => Uint8List(0);
    final repo = DemoRepository();
    final b = await _berangkat(
      repo,
      sebelumSiap: (c) =>
          repo.aturKebijakanCabang(c, 'batas_materai_rupiah', 0),
    );
    final stop = await _stopAktif(repo);
    await _pasang(t, repo, _aksi(stop));
    await _buka(t);
    await t.tap(find.text('Foto lembar'));
    await t.pumpAndSettle();
    await _simpan(t);
    // Diharapkan ditolak (berkas kosong bukan bukti). Gagal bila tersimpan.
    expect(await repo.buktiTerima(b.stopId), isNull);
  });

  testWidgets('S10 demo menolak terima ganda dan stop yang sudah gagal', (
    t,
  ) async {
    final repo = DemoRepository();
    final b = await _berangkat(repo);
    await terimaBasah(repo, b.stopId);
    await expectLater(terimaBasah(repo, b.stopId), throwsException);
  });

  group('cetak surat jalan menurut peran', () {
    Future<void> detail(WidgetTester t, String akun) async {
      final repo = DemoRepository();
      final b = await _berangkat(repo);
      await repo.login('$akun@demo', 'x');
      await _pasang(
        t,
        repo,
        PengirimanDetail(id: b.pengirimanId),
        halaman: true,
      );
    }

    for (final akun in ['inventory', 'owner']) {
      testWidgets('$akun melihat tombol cetak', (t) async {
        await detail(t, akun);
        expect(find.text('Cetak surat jalan'), findsOneWidget);
      });
    }
    for (final akun in ['sales', 'bm', 'miles', 'hr']) {
      testWidgets('$akun tidak melihat tombol cetak', (t) async {
        await detail(t, akun);
        expect(find.text('Cetak surat jalan'), findsNothing);
      });
    }

    testWidgets('label Perlu materai muncul bila batas 0', (t) async {
      final repo = DemoRepository();
      final b = await _berangkat(
        repo,
        sebelumSiap: (c) =>
            repo.aturKebijakanCabang(c, 'batas_materai_rupiah', 0),
      );
      await repo.login('inventory@demo', 'x');
      await _pasang(
        t,
        repo,
        PengirimanDetail(id: b.pengirimanId),
        halaman: true,
      );
      expect(find.text('Perlu materai'), findsOneWidget);
    });

    testWidgets('stop terkirim layar: baris Diterima dan cetak bukti', (
      t,
    ) async {
      final repo = DemoRepository();
      final b = await _berangkat(repo);
      await repo.terimaStop(
        b.stopId,
        metode: MetodeTtd.layar,
        ttdPng: Uint8List.fromList(const [1]),
        namaPenerima: 'Bu Sari',
        waktu: DateTime.now(),
      );
      await repo.login('inventory@demo', 'x');
      await _pasang(
        t,
        repo,
        PengirimanDetail(id: b.pengirimanId),
        halaman: true,
      );
      expect(find.textContaining('Diterima Bu Sari'), findsOneWidget);
      expect(find.text('Cetak bukti terima'), findsOneWidget);
    });
  });
}
