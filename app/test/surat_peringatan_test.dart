import 'package:flutter_test/flutter_test.dart';
import 'package:utomo_mobile/data/demo_repository.dart';

void main() {
  test(
    'HR menerbitkan dan membatalkan; sales dan diri sendiri ditolak',
    () async {
      final r = DemoRepository();
      await r.login('hr@demo', 'x');
      final saya = (await r.currentProfile())!.id;
      final k = (await r.karyawan()).firstWhere((x) => x.id != saya);
      final sekarang = DateTime.now();
      await expectLater(
        r.terbitkanPeringatan(k.id, 'sp1', 'pendek', sekarang),
        throwsA(predicate((e) => '$e'.contains('minimal 10'))),
      );
      await r.terbitkanPeringatan(
        k.id,
        'sp1',
        'Terlambat berulang tanpa kabar',
        sekarang,
      );
      var daftar = await r.suratPeringatan(k.id);
      expect(daftar, hasLength(1));
      expect(daftar.first.masihBerlaku(sekarang), isTrue);
      await r.batalkanPeringatan(daftar.first.id, 'Salah catat');
      daftar = await r.suratPeringatan(k.id);
      expect(daftar.first.dibatalkan, isTrue);
      expect(daftar.first.masihBerlaku(sekarang), isFalse);
      await expectLater(
        r.terbitkanPeringatan(saya, 'sp1', 'Alasan cukup panjang', sekarang),
        throwsException,
      );
      await r.login('sales@demo', 'x');
      await expectLater(
        r.terbitkanPeringatan(k.id, 'sp1', 'Alasan cukup panjang', sekarang),
        throwsException,
      );
    },
  );
}
