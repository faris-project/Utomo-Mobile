import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/models/models.dart';

import 'alur_helper.dart';

final _bita = Uint8List.fromList(const [1, 2, 3]);

/// Satu pesanan siap angkut, dimuat dan berangkat; kurir Miles sedang login.
Future<({String stopId, String pesananId, String cabangId})> _berangkat(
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
  return (
    stopId: g.stops.single.id,
    pesananId: ids.single,
    cabangId: bm.cabangId!,
  );
}

void main() {
  test(
    'aturan terkunci saat siap: bebas bila layar aktif dan di bawah batas',
    () async {
      final repo = DemoRepository();
      final b = await _berangkat(repo);
      expect(await repo.aturanTtd(b.pesananId), AturanTerima.bebas);
      await repo.terimaStop(
        b.stopId,
        metode: MetodeTtd.layar,
        ttdPng: _bita,
        namaPenerima: ' Bu Sari ',
        waktu: DateTime.now(),
      );
      final bukti = (await repo.buktiTerima(b.stopId))!;
      expect(bukti.namaPenerima, 'Bu Sari');
      expect(await repo.unduhBukti(bukti.ttdPath!), _bita);
      final stop = (await repo.pengiriman()).single.stops.single;
      expect(stop.status, StopStatus.terkirim);
      expect(stop.bukti?.metode, MetodeTtd.layar);
    },
  );

  test('basah_materai menolak tanda tangan layar', () async {
    final repo = DemoRepository();
    final b = await _berangkat(
      repo,
      sebelumSiap: (c) =>
          repo.aturKebijakanCabang(c, 'batas_materai_rupiah', 0),
    );
    expect(await repo.aturanTtd(b.pesananId), AturanTerima.basahMaterai);
    await expectLater(
      repo.terimaStop(
        b.stopId,
        metode: MetodeTtd.layar,
        ttdPng: _bita,
        namaPenerima: 'Bu Sari',
        waktu: DateTime.now(),
      ),
      throwsException,
    );
    await terimaBasah(repo, b.stopId);
    expect((await repo.buktiTerima(b.stopId))?.metode, MetodeTtd.basah);
  });

  test(
    'basah tanpa foto dan layar tanpa nama ditolak; stop tetap menunggu',
    () async {
      final repo = DemoRepository();
      final b = await _berangkat(repo);
      await expectLater(
        repo.terimaStop(
          b.stopId,
          metode: MetodeTtd.basah,
          waktu: DateTime.now(),
        ),
        throwsException,
      );
      await expectLater(
        repo.terimaStop(
          b.stopId,
          metode: MetodeTtd.layar,
          ttdPng: _bita,
          namaPenerima: '  ',
          waktu: DateTime.now(),
        ),
        throwsException,
      );
      expect(
        (await repo.pengiriman()).single.stops.single.status,
        StopStatus.menunggu,
      );
      expect(await repo.buktiTerima(b.stopId), isNull);
    },
  );

  test('kunci tidak berubah setelah batas diubah', () async {
    final repo = DemoRepository();
    final b = await _berangkat(repo);
    await repo.login('bm@demo', 'x');
    await repo.aturKebijakanCabang(b.cabangId, 'batas_materai_rupiah', 0);
    await repo.aturKebijakanCabang(b.cabangId, 'ttd_layar_aktif', 0);
    expect(await repo.aturanTtd(b.pesananId), AturanTerima.bebas);
    await repo.login('miles@demo', 'x');
    await repo.terimaStop(
      b.stopId,
      metode: MetodeTtd.layar,
      ttdPng: _bita,
      namaPenerima: 'Pak Budi',
      waktu: DateTime.now(),
    );
  });

  test(
    'BM tidak bisa mengatur cabang lain; null menghapus pengecualian',
    () async {
      final repo = DemoRepository();
      await repo.login('bm@demo', 'x');
      final cabang = (await repo.login('bm@demo', 'x')).cabangId!;
      await expectLater(
        repo.aturKebijakanCabang('cabang-lain', 'ttd_layar_aktif', 0),
        throwsException,
      );
      await repo.aturKebijakanCabang(cabang, 'ttd_layar_aktif', 0);
      expect(await repo.kebijakanCabang(cabang), {'ttd_layar_aktif': 0});
      await repo.aturKebijakanCabang(cabang, 'ttd_layar_aktif', null);
      expect(await repo.kebijakanCabang(cabang), isEmpty);
      await expectLater(
        repo.aturKebijakanCabang(cabang, 'kurir_customer_hari', 1),
        throwsException,
        reason: 'bukan kebijakan per cabang',
      );
      await repo.login('owner@demo', 'x');
      await repo.aturKebijakanCabang('cabang-lain', 'ttd_layar_aktif', 0);
    },
  );
}
