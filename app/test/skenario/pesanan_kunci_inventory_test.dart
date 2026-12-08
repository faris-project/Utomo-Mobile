import 'package:flutter_test/flutter_test.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/models/models.dart';

import '../alur_helper.dart';

Matcher gagal([String? teks]) => throwsA(
  predicate((e) => e is Exception && (teks == null || '$e'.contains(teks))),
);

void main() {
  test(
    'batalkanPesanan: hanya pemilik, hanya diajukan, alasan wajib',
    () async {
      final r = DemoRepository();
      final id = (await buatPesanan(r, n: 1)).first;
      await r.login('sales@demo', 'x');
      await expectLater(r.batalkanPesanan(id, '   '), gagal('alasan'));
      for (final akun in ['bm', 'inventory', 'owner', 'rm', 'miles']) {
        await r.login('$akun@demo', 'x');
        await expectLater(r.batalkanPesanan(id, 'x'), gagal(), reason: akun);
      }
      await r.login('sales@demo', 'x');
      await r.batalkanPesanan(id, 'salah customer');
      await expectLater(r.batalkanPesanan(id, 'lagi'), gagal());
      final o = (await r.pesanan()).firstWhere((x) => x.id == id);
      expect(o.status, PesananStatus.dibatalkan);
      expect(o.alasanBatal, 'salah customer');
    },
  );

  test(
    'setelah dibatalkan: tak bisa disetujui, diajukan ulang, atau diubah',
    () async {
      final r = DemoRepository();
      final id = (await buatPesanan(r, n: 1)).first;
      await r.login('sales@demo', 'x');
      await r.batalkanPesanan(id, 'batal');
      await expectLater(
        r.ubahStatusPesanan(id, PesananStatus.diajukan),
        gagal(),
      );
      final ct = (await r.produk(cabangId: 'x')).firstOrNull;
      final o = (await r.pesanan()).firstWhere((x) => x.id == id);
      if (ct != null) {
        await expectLater(
          r.simpanPesanan(
            PesananBaru(
              id: id,
              customerId: o.customerId,
              tanggal: DateTime.now(),
              ajukan: false,
              items: [ItemBaru(produk: ct, qty: 1, harga: ct.harga)],
            ),
            (await r.currentProfile())!,
          ),
          gagal(),
        );
      }
      await r.login('bm@demo', 'x');
      await expectLater(r.setujuiPesanan(id, setuju: true), gagal());
    },
  );

  test('pesanan disetujui, draft: batalkanPesanan ditolak', () async {
    final r = DemoRepository();
    final ids = await buatPesanan(r, n: 2);
    await setujuiPenuh(r, [ids.first]);
    await r.login('sales@demo', 'x');
    await expectLater(r.batalkanPesanan(ids.first, 'x'), gagal());
    final sales = (await r.currentProfile())!;
    final ct = (await r.produk(cabangId: sales.cabangId)).first;
    final cust = (await r.customers()).first;
    await r.simpanPesanan(
      PesananBaru(
        customerId: cust.id,
        tanggal: DateTime.now(),
        ajukan: false,
        items: [ItemBaru(produk: ct, qty: 1, harga: ct.harga)],
      ),
      sales,
    );
    final draft = (await r.pesanan()).firstWhere(
      (o) => o.status == PesananStatus.draft,
    );
    await expectLater(r.batalkanPesanan(draft.id, 'x'), gagal());
  });

  test(
    'K-013: setelah BM menyetujui (tahap 1) pemilik tak bisa membatalkan',
    () async {
      final r = DemoRepository();
      final id = (await buatPesanan(r, n: 1)).first;
      await r.login('bm@demo', 'x');
      await r.setujuiPesanan(id, setuju: true);
      await r.login('sales@demo', 'x');
      await expectLater(r.batalkanPesanan(id, 'x'), gagal());
    },
  );

  test('inventory: pesanan diajukan dan customernya tak terlihat; terlihat setelah disetujui', () async {
    final r = DemoRepository();
    final ids = await buatPesanan(r, n: 2);
    await r.login('inventory@demo', 'x');
    final awal = (await r.pesanan()).map((o) => o.id).toSet();
    expect(awal.intersection(ids.toSet()), isEmpty);
    final custAwal = (await r.customers()).map((c) => c.id).toSet();
    final custPesanan = {for (final o in await _semua(r, ids)) o.customerId};
    expect(custAwal.intersection(custPesanan), isEmpty);

    await setujuiPenuh(r, [ids.first]);
    await r.login('inventory@demo', 'x');
    final lihat = (await r.pesanan()).map((o) => o.id).toSet();
    expect(lihat, contains(ids.first));
    expect(lihat, isNot(contains(ids.last)));
    final cust = (await r.customers()).map((c) => c.id).toSet();
    expect(
      cust,
      isNot(contains((await _semua(r, [ids.last])).first.customerId)),
    );
  });

  test('inventory: dibatalkan sebelum siap angkut hilang dari daftar; sesudah siap tetap terbaca', () async {
    final r = DemoRepository();
    final ids = await buatPesanan(r, n: 2);
    await setujuiPenuh(r, ids);
    await siapkan(r, [ids.first]);
    for (final id in ids) {
      await r.login('sales@demo', 'x');
      await r.ajukanPembatalan(id, 'customer batal');
      await r.login('bm@demo', 'x');
      await r.putuskanPembatalan(id, setuju: true);
      // jenjang persetujuan bisa lebih dari BM; lanjutkan bila perlu
      for (final akun in ['rm', 'owner']) {
        await r.login('$akun@demo', 'x');
        try {
          await r.putuskanPembatalan(id, setuju: true);
        } on Exception catch (_) {}
      }
    }
    await r.login('inventory@demo', 'x');
    final lihat = {for (final o in await r.pesanan()) o.id: o.status};
    final batal = {
      for (final o in await r.pesanan())
        if (o.status == PesananStatus.dibatalkan) o.id,
    };
    expect(lihat.keys, isNot(contains(ids.last)), reason: 'belum siap angkut');
    expect(batal, contains(ids.first), reason: 'sudah siap angkut');
  });
}

Future<List<Pesanan>> _semua(DemoRepository r, List<String> ids) async {
  await r.login('owner@demo', 'x');
  return (await r.pesanan()).where((o) => ids.contains(o.id)).toList();
}
