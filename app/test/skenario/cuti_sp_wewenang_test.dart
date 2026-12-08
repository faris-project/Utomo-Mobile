import 'package:flutter_test/flutter_test.dart';
import 'package:utomo_mobile/data/demo_repository.dart';

Matcher gagal() => throwsA(isA<Exception>());

void main() {
  final besok = DateTime.now().add(const Duration(days: 30));

  Future<String> ajukan(DemoRepository r, String akun) async {
    await r.login('$akun@demo', 'x');
    final saya = (await r.currentProfile())!.id;
    await r.ajukanCuti('cuti', besok, besok, 'Keperluan keluarga');
    return (await r.pengajuanCuti()).firstWhere((c) => c.profileId == saya).id;
  }

  test('A-017: BM memutus cuti inventory dan kurir; supervisor, sales, diri sendiri tidak', () async {
    final r = DemoRepository();
    final inv = await ajukan(r, 'inventory');
    final kur = await ajukan(r, 'miles');
    for (final akun in ['supervisor', 'sales', 'inventory', 'miles']) {
      await r.login('$akun@demo', 'x');
      await expectLater(r.putuskanCuti(inv, true), gagal(), reason: akun);
      await expectLater(r.putuskanCuti(kur, true), gagal(), reason: akun);
    }
    await r.login('bm@demo', 'x');
    await r.putuskanCuti(inv, true);
    await r.putuskanCuti(kur, true);
    await expectLater(
      r.putuskanCuti(inv, false),
      gagal(),
      reason: 'sudah diputus',
    );
  });

  test('SP: BM, supervisor, kurir, inventory tidak berwenang; Owner ke dirinya sendiri ditolak', () async {
    final r = DemoRepository();
    await r.login('hr@demo', 'x');
    final sasaran = (await r.karyawan()).first.id;
    for (final akun in ['bm', 'supervisor', 'miles', 'inventory', 'rm']) {
      await r.login('$akun@demo', 'x');
      await expectLater(
        r.terbitkanPeringatan(
          sasaran,
          'sp1',
          'Alasan cukup panjang',
          DateTime.now(),
        ),
        gagal(),
        reason: akun,
      );
    }
    await r.login('owner@demo', 'x');
    final owner = (await r.currentProfile())!.id;
    await expectLater(
      r.terbitkanPeringatan(
        owner,
        'sp1',
        'Alasan cukup panjang',
        DateTime.now(),
      ),
      gagal(),
    );
    await expectLater(
      r.terbitkanPeringatan(
        sasaran,
        'sp1',
        'Alasan cukup panjang',
        DateTime.now().add(const Duration(days: 2)),
      ),
      gagal(),
    );
    await expectLater(
      r.terbitkanPeringatan(
        sasaran,
        'tidak_ada',
        'Alasan cukup panjang',
        DateTime.now(),
      ),
      gagal(),
    );
  });

  test('SP: surat yang sudah dibatalkan tak bisa dibatalkan lagi; peringatan SP3 langsung boleh', () async {
    final r = DemoRepository();
    await r.login('hr@demo', 'x');
    final saya = (await r.currentProfile())!.id;
    final k = (await r.karyawan()).firstWhere((x) => x.id != saya).id;
    await r.terbitkanPeringatan(
      k,
      'sp3',
      'Pelanggaran berat berulang',
      DateTime.now(),
    );
    final s = (await r.suratPeringatan(k)).first;
    await r.batalkanPeringatan(s.id, 'Salah orang');
    await expectLater(r.batalkanPeringatan(s.id, 'Salah orang'), gagal());
    await expectLater(r.batalkanPeringatan(s.id, 'x'), gagal());
  });
}
