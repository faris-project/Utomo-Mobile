import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/models/belanja.dart';
import 'package:utomo_mobile/models/models.dart';
import 'package:utomo_mobile/models/ringkasan.dart';
import 'package:utomo_mobile/providers.dart';
import 'package:utomo_mobile/ui/home_shell.dart';

void main() {
  test('demo: retensi punya terlambat, jatuh tempo, dan sesuai', () async {
    final repo = DemoRepository();
    await repo.isiContoh();
    await repo.login('bm@demo', 'x');
    final b = hitungBelanja(await repo.pesanan(), DateTime.now());
    final status = b.values.map((x) => x.status).toSet();
    expect(
      status,
      containsAll([
        StatusRetensi.terlambat,
        StatusRetensi.jatuhTempo,
        StatusRetensi.aman,
      ]),
    );
  });

  test('demo: omzet BM tersebar di beberapa bulan', () async {
    final repo = DemoRepository();
    await repo.isiContoh();
    await repo.login('bm@demo', 'x');
    final r = RingkasanPesanan.hitung(await repo.pesanan(), DateTime.now());
    expect(r.tren.where((t) => t.omzet > 0).length, greaterThanOrEqualTo(5));
  });

  test('demo: data HR lengkap untuk 5 karyawan dan satu SP aktif', () async {
    final repo = DemoRepository();
    await repo.login('hr@demo', 'x');
    final k = await repo.karyawan();
    expect(k.where((x) => x.hrLengkap).length, greaterThanOrEqualTo(5));
    final sp = [for (final x in k) ...await repo.suratPeringatan(x.id)]
        .where((s) => s.masihBerlaku(DateTime.now()));
    expect(sp.length, 1);
  });

  test('demo: pesanan perlu disiapkan belum punya qtySiap', () async {
    final repo = DemoRepository();
    await repo.isiContoh();
    await repo.login('inventory@demo', 'x');
    final perlu = (await repo.pesanan()).where(
      (o) => o.status == PesananStatus.disetujui && !o.siap,
    );
    expect(perlu, isNotEmpty);
    for (final o in perlu) {
      expect(o.items.every((i) => i.qtySiap == null), isTrue);
    }
  });

  test('pencarian customer direset setelah meninggalkan tab Customer', () {
    final c = ProviderContainer(
      overrides: [repositoryProvider.overrideWithValue(DemoRepository())],
    );
    addTearDown(c.dispose);
    c.read(navMenuProvider.notifier).go('Customer');
    c.read(filterProvider.notifier).set(const CustomerFilter(query: 'maju'));
    c.read(navMenuProvider.notifier).go('Pesanan');
    expect(c.read(filterProvider).query, isEmpty);
  });
}
