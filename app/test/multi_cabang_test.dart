import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:utomo_mobile/data/demo_repository.dart';
import 'package:utomo_mobile/providers.dart';

void main() {
  Future<ProviderContainer> masuk(String akun) async {
    final repo = DemoRepository(contoh: true, banyakCabang: true);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final c = ProviderContainer(
      overrides: [repositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(c.dispose);
    await c.read(sessionProvider.notifier).login('$akun@demo', 'x');
    return c;
  }

  test('Owner melihat empat kantor di empat provinsi', () async {
    final c = await masuk('owner');
    final cabang = await c.read(cabangProvider.future);
    expect(cabang.map((x) => x.nama), [
      'Purbalingga',
      'Cirebon',
      'Malang',
      'Sleman',
    ]);
    expect(cabang.map((x) => x.provinsi).toSet(), hasLength(4));
  });

  test('filter kantor menyaring customer, pesanan, dan wilayah', () async {
    final c = await masuk('owner');
    final semuaCust = (await c.read(customersProvider.future)).length;
    final semuaPsn = (await c.read(pesananProvider.future)).length;
    c.read(cabangFilterProvider.notifier).pilih('mlg');
    final cust = await c.read(customersProvider.future);
    final psn = await c.read(pesananProvider.future);
    final wil = await c.read(analisaProvider.future);
    expect(cust, isNotEmpty);
    expect(cust.every((x) => x.cabangId == 'mlg'), isTrue);
    expect(cust.length, lessThan(semuaCust));
    expect(psn, hasLength(10));
    expect(psn.length, lessThan(semuaPsn));
    expect(wil.every((w) => w.cabangId == 'mlg'), isTrue);
    expect(wil, isNotEmpty);
    c.read(cabangFilterProvider.notifier).pilih(null);
    expect((await c.read(customersProvider.future)).length, semuaCust);
  });

  test('BM hanya melihat kantornya, tanpa data kantor lain', () async {
    final c = await masuk('bm');
    final cabang = await c.read(cabangProvider.future);
    expect(cabang.map((x) => x.id), ['pbg']);
    final cust = await c.read(customersProvider.future);
    expect(cust.every((x) => x.cabangId == 'pbg'), isTrue);
  });

  test('filter kembali ke semua kantor saat sesi berganti', () async {
    final c = await masuk('owner');
    c.read(cabangFilterProvider.notifier).pilih('cbn');
    await c.read(sessionProvider.notifier).login('rm@demo', 'x');
    expect(c.read(cabangFilterProvider), isNull);
  });
}
