import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'absensi_page.dart';
import 'customer_page.dart';
import 'format.dart';
import 'home_shell.dart';
import 'komponen.dart';
import 'pesanan_list.dart';
import 'theme.dart';

/// Ringkasan keseluruhan. Setiap bagian punya satu angka utama dan baris rincian yang bisa
/// diketuk menuju daftar atau halaman yang menghitungnya.
class BerandaPage extends ConsumerWidget {
  const BerandaPage({super.key, required this.profile});
  final Profile profile;

  bool get _sales => profile.role == UserRole.sales;

  Future<void> _daftarCustomer(
    BuildContext context,
    WidgetRef ref,
    CustomerFilter f,
  ) async {
    final filter = ref.read(filterProvider.notifier)..set(f);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Customer')),
          body: CustomerPage(tombolPesan: _sales),
        ),
      ),
    );
    filter.reset(); // filter ini milik Beranda, jangan terbawa ke tab Customer
  }

  void _daftarPesanan(BuildContext context, PesananStatus s) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => Scaffold(
            appBar: AppBar(title: Text('Pesanan ${s.label.toLowerCase()}')),
            body: PesananList(statusAwal: s),
          ),
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final go = ref.read(navMenuProvider.notifier).go;

    Widget muat<T>(
      AsyncValue<T> d,
      String apa,
      VoidCallback coba,
      Widget Function(T) isi,
    ) => d.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Text('Memuat…'),
      ),
      error: (e, _) => Row(
        children: [
          Expanded(child: Text('Gagal memuat $apa.')),
          TextButton(onPressed: coba, child: const Text('Coba lagi')),
        ],
      ),
      data: isi,
    );

    return KolomTengah(
      lebarMaks: 800,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const CatatanDataUji(),
          if (profile.role.bisaAbsen) const AbsensiCard(),
          _Bagian(
            judul: 'Pesanan',
            onTap: () => go('Pesanan'),
            child: muat<List<Pesanan>>(
              ref.watch(pesananProvider),
              'pesanan',
              () => ref.invalidate(pesananProvider),
              (list) {
                if (list.isEmpty) {
                  return Text('Belum ada pesanan.', style: t.bodySmall);
                }
                final now = DateTime.now();
                int n(PesananStatus s) =>
                    list.where((p) => p.status == s).length;
                final bulanIni = list
                    .where(
                      (p) =>
                          p.status == PesananStatus.disetujui &&
                          p.tanggal.year == now.year &&
                          p.tanggal.month == now.month,
                    )
                    .fold<double>(0, (a, p) => a + p.total);
                final putus =
                    n(PesananStatus.disetujui) + n(PesananStatus.ditolak);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Utama(
                      nilai: rupiah(bulanIni),
                      keterangan:
                          'disetujui bulan ini'
                          '${putus == 0 ? '' : ' · ${persen(n(PesananStatus.disetujui) / putus * 100)} dari $putus pesanan yang diputuskan'}',
                    ),
                    _Daftar([
                      for (final s in PesananStatus.values)
                        _BarisAngka(
                          label: s.label,
                          warna: warnaPesanan(s),
                          nilai: '${n(s)}',
                          onTap: () => _daftarPesanan(context, s),
                        ),
                    ]),
                  ],
                );
              },
            ),
          ),
          _Bagian(
            judul: 'Customer',
            onTap: () => go('Customer'),
            child: muat<List<Customer>>(
              ref.watch(customersProvider),
              'customer',
              () => ref.invalidate(customersProvider),
              (list) {
                if (list.isEmpty) {
                  return Text('Belum ada customer.', style: t.bodySmall);
                }
                final potensi = list.fold<double>(
                  0,
                  (a, c) => a + c.potensiOmzet,
                );
                int n(CustomerStatus s) =>
                    list.where((c) => c.status == s).length;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Utama(
                      nilai: '${n(CustomerStatus.aktif)} aktif',
                      keterangan:
                          'dari ${list.length} customer · potensi ${rupiah(potensi)}/bln',
                    ),
                    _Daftar([
                      for (final s in CustomerStatus.values)
                        _BarisAngka(
                          label: s.label,
                          warna: warnaStatus(s),
                          nilai: '${n(s)}',
                          onTap: () => _daftarCustomer(
                            context,
                            ref,
                            CustomerFilter(status: {s}),
                          ),
                        ),
                    ]),
                  ],
                );
              },
            ),
          ),
          if (profile.role.bisaAnalisa) ...[
            _Bagian(
              judul: 'Kinerja cabang',
              onTap: () => go('Analisa'),
              child: muat<List<WilayahStat>>(
                ref.watch(analisaProvider),
                'analisa',
                () => ref.invalidate(analisaProvider),
                (rows) {
                  final aktif = rows.fold<int>(
                    0,
                    (a, r) => a + r.customerAktif,
                  );
                  final potensi = rows.fold<int>(0, (a, r) => a + r.potensi);
                  final omzet = rows.fold<double>(0, (a, r) => a + r.omzet);
                  final belum = rows
                      .where((r) => r.status == StatusPenetrasi.belumTergarap)
                      .length;
                  final prioritas = rows
                      .where((r) => r.skorPrioritas != null)
                      .take(3)
                      .toList(); // sudah urut skor
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Utama(
                        nilai: rupiah(omzet),
                        keterangan: 'omzet 6 bulan, semua kecamatan',
                      ),
                      _Daftar([
                        _BarisAngka(
                          label: 'Penetrasi',
                          nilai: potensi == 0
                              ? '–'
                              : persenPenetrasi(aktif / potensi * 100),
                          catatan: '$aktif aktif dari potensi $potensi',
                          onTap: () => go('Analisa'),
                        ),
                        _BarisAngka(
                          label: 'Belum tergarap',
                          warna: warnaPenetrasi(StatusPenetrasi.belumTergarap),
                          nilai: '$belum',
                          catatan: 'dari ${rows.length} kecamatan',
                          onTap: () => go('Analisa'),
                        ),
                      ]),
                      if (prioritas.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        Text('Prioritas ekspansi', style: t.titleSmall),
                        Text(
                          'Skor tertinggi paling perlu tambahan sales atau subdistributor.',
                          style: t.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        _Daftar([
                          for (final r in prioritas)
                            _BarisAngka(
                              label: r.kecamatan,
                              warna: warnaPenetrasi(r.status),
                              nilai: 'skor ${r.skorPrioritas?.round()}',
                              catatan:
                                  '${r.customerAktif} aktif dari potensi ${r.potensi}',
                              onTap: () => _daftarCustomer(
                                context,
                                ref,
                                CustomerFilter(kecamatan: r.kecamatan),
                              ),
                            ),
                        ]),
                      ],
                    ],
                  );
                },
              ),
            ),
            _Bagian(
              judul: 'Kinerja sales',
              onTap: () => go('Sales'),
              child: muat<List<SalesStat>>(
                ref.watch(salesStatProvider),
                'kinerja sales',
                () => ref.invalidate(salesStatProvider),
                (rows) {
                  if (rows.isEmpty) {
                    return Text(
                      'Belum ada sales di cabang ini.',
                      style: t.bodySmall,
                    );
                  }
                  final urut = [...rows]
                    ..sort((a, b) => b.omzet.compareTo(a.omzet));
                  final valid = rows.fold<int>(
                    0,
                    (a, r) => a + r.kunjunganValid,
                  );
                  final total = rows.fold<int>(
                    0,
                    (a, r) => a + r.kunjunganTotal,
                  );
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _Utama(
                        nilai: total == 0 ? '–' : persen(valid / total * 100),
                        keterangan:
                            'kunjungan valid, 30 hari ($valid dari $total)',
                      ),
                      _Daftar([
                        for (final s in urut.take(3))
                          _BarisAngka(
                            label: s.sales,
                            nilai: rupiah(s.omzet),
                            catatan: s.jumlahCustomer == 0
                                ? 'Belum punya customer'
                                : '${persen(s.customerDikunjungi / s.jumlahCustomer * 100)} customer dikunjungi',
                            onTap: () => go('Sales'),
                          ),
                      ]),
                    ],
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Judul bagian yang bisa diketuk untuk membuka halaman penuhnya.
class _Bagian extends StatelessWidget {
  const _Bagian({
    required this.judul,
    required this.onTap,
    required this.child,
  });
  final String judul;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 24),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    judul,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const Icon(Icons.chevron_right, color: warnaNetral),
              ],
            ),
          ),
        ),
        child,
      ],
    ),
  );
}

/// Angka utama sebuah bagian, satu per bagian.
class _Utama extends StatelessWidget {
  const _Utama({required this.nilai, required this.keterangan});
  final String nilai;
  final String keterangan;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(nilai, style: t.headlineSmall?.copyWith(fontSize: 26)),
          Text(keterangan, style: t.bodySmall),
        ],
      ),
    );
  }
}

class _Daftar extends StatelessWidget {
  const _Daftar(this.baris);
  final List<Widget> baris;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        for (var i = 0; i < baris.length; i++) ...[
          if (i > 0) const Divider(),
          baris[i],
        ],
      ],
    ),
  );
}

class _BarisAngka extends StatelessWidget {
  const _BarisAngka({
    required this.label,
    required this.nilai,
    required this.onTap,
    this.catatan,
    this.warna,
  });
  final String label;
  final String nilai;
  final String? catatan;
  final Color? warna;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    warna == null ? Text(label) : LabelStatus(label, warna!),
                    if (catatan != null) Text(catatan!, style: t.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(nilai, style: t.titleSmall),
              const Icon(Icons.chevron_right, size: 18, color: warnaNetral),
            ],
          ),
        ),
      ),
    );
  }
}
