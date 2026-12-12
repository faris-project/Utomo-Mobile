import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'home_shell.dart';
import 'komponen.dart';
import 'sales_page.dart';
import 'theme.dart';

/// Analisa wilayah dan kinerja sales dalam satu menu, dua tab.
class AnalisaPage extends StatelessWidget {
  const AnalisaPage({super.key, this.tabAwal = 0});
  final int tabAwal;

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    initialIndex: tabAwal,
    child: const Column(
      children: [
        KolomTengah(
          lebarMaks: 900,
          child: Column(
            children: [
              Align(alignment: Alignment.centerLeft, child: FilterCabang()),
              TabBar(
                tabs: [
                  Tab(text: 'Wilayah'),
                  Tab(text: 'Sales'),
                ],
              ),
            ],
          ),
        ),
        Expanded(child: TabBarView(children: [_Wilayah(), SalesPage()])),
      ],
    ),
  );
}

class _Wilayah extends ConsumerWidget {
  const _Wilayah();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(analisaProvider);
    return data.when(
      loading: () => const RangkaDaftar(),
      error: (e, _) => StatusError(
        apa: 'analisa wilayah',
        error: e,
        onCoba: () => ref.invalidate(analisaProvider),
      ),
      data: (rows) => rows.isEmpty
          ? const StatusKosong(
              judul: 'Belum ada wilayah',
              pesan: 'Cabang ini belum punya data kecamatan. Tambahkan wilayah lebih dulu agar analisa bisa dihitung.',
            )
          : _Isi(rows: rows),
    );
  }
}

class _Isi extends ConsumerWidget {
  const _Isi({required this.rows});
  final List<WilayahStat> rows;

  void _keKecamatan(WidgetRef ref, String kecamatan) {
    ref.read(filterProvider.notifier).set(CustomerFilter(kecamatan: kecamatan));
    ref.read(navMenuProvider.notifier).go('Customer');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final totalCustomer = rows.fold<int>(0, (a, r) => a + r.jumlahCustomer);
    final totalAktif = rows.fold<int>(0, (a, r) => a + r.customerAktif);
    final totalOmzet = rows.fold<double>(0, (a, r) => a + r.omzet);
    final belum = rows
        .where((r) => r.status == StatusPenetrasi.belumTergarap)
        .length;
    final kosong = rows.where((r) => r.jumlahCustomer == 0).length;
    final prioritas = rows
        .where((r) => r.skorPrioritas != null)
        .take(5)
        .toList(); // sudah urut skor
    final byOmzet = [...rows]..sort((a, b) => b.omzet.compareTo(a.omzet));
    final maksOmzet = byOmzet.isEmpty ? 0.0 : byOmzet.first.omzet;

    return KolomTengah(
      lebarMaks: 900,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text('Prioritas ekspansi', style: t.titleMedium),
          const SizedBox(height: 2),
          Text(
            'Skor = 60% belum tergarap + 40% ukuran potensi. Skor tertinggi paling perlu tambahan sales atau subdistributor. Ketuk untuk melihat customer di kecamatan itu.',
            style: t.bodySmall,
          ),
          const SizedBox(height: 8),
          if (prioritas.isEmpty)
            Text(
              'Belum ada kecamatan yang perlu diprioritaskan.',
              style: t.bodyMedium,
            )
          else
            KartuHidup(
              child: Column(
                children: [
                  for (var i = 0; i < prioritas.length; i++) ...[
                    if (i > 0) const Divider(),
                    _BarisPrioritas(
                      stat: prioritas[i],
                      onTap: () => _keKecamatan(ref, prioritas[i].kecamatan),
                    ),
                  ],
                ],
              ),
            ),
          const SizedBox(height: 24),
          Text('Ringkasan cabang', style: t.titleMedium),
          const SizedBox(height: 8),
          KartuHidup(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: LayoutBuilder(
                builder: (context, c) {
                  final kolom = c.maxWidth >= 520 ? 4 : 2;
                  final lebar = (c.maxWidth - 16 * (kolom - 1)) / kolom;
                  Widget angka(
                    String judul,
                    String nilai,
                    String catatan, {
                    Color? warna,
                  }) => SizedBox(
                    width: lebar,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(judul, style: t.labelMedium),
                        const SizedBox(height: 2),
                        Text(
                          nilai,
                          style: t.titleMedium?.copyWith(color: warna),
                        ),
                        Text(catatan, style: t.bodySmall),
                      ],
                    ),
                  );
                  return Wrap(
                    spacing: 16,
                    runSpacing: 16,
                    children: [
                      angka('Customer', '$totalCustomer', '$totalAktif aktif'),
                      angka(
                        'Omzet 6 bulan',
                        rupiah(totalOmzet),
                        'semua kecamatan',
                      ),
                      angka(
                        'Belum tergarap',
                        '$belum',
                        'dari ${rows.length} kecamatan',
                        warna: warnaBuruk,
                      ),
                      angka('Tanpa customer', '$kosong', 'kecamatan'),
                    ],
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text('Omzet per kecamatan', style: t.titleMedium),
          const SizedBox(height: 2),
          Text(
            'Urut dari omzet terbesar. Batang membandingkan dengan kecamatan teratas.',
            style: t.bodySmall,
          ),
          const SizedBox(height: 8),
          KartuHidup(
            child: Column(
              children: [
                for (var i = 0; i < byOmzet.length; i++) ...[
                  if (i > 0) const Divider(),
                  _BarisKecamatan(
                    stat: byOmzet[i],
                    maks: maksOmzet,
                    onTap: () => _keKecamatan(ref, byOmzet[i].kecamatan),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Penetrasi = customer aktif ÷ potensi target. Ambang: tergarap ≥ 60%, berkembang ≥ 25%.',
            style: t.bodySmall,
          ),
        ],
      ),
    );
  }
}

class _BarisPrioritas extends StatelessWidget {
  const _BarisPrioritas({required this.stat, required this.onTap});
  final WilayahStat stat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final r = stat;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            SizedBox(
              width: 32,
              child: Text('${r.skorPrioritas?.round()}', style: t.titleMedium),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.kecamatan, style: t.titleSmall),
                  const SizedBox(height: 2),
                  Wrap(
                    spacing: 12,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      LabelStatus(r.status.label, warnaPenetrasi(r.status)),
                      Text(
                        '${r.customerAktif} aktif dari potensi ${r.potensi}',
                        style: t.bodySmall,
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right, color: warnaNetral),
          ],
        ),
      ),
    );
  }
}

class _BarisKecamatan extends StatelessWidget {
  const _BarisKecamatan({
    required this.stat,
    required this.maks,
    required this.onTap,
  });
  final WilayahStat stat;
  final double maks;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final r = stat;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(r.kecamatan, style: t.titleSmall)),
                Text(rupiah(r.omzet), style: t.titleSmall),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: maks == 0 ? 0 : (r.omzet / maks).clamp(0, 1).toDouble(),
              minHeight: 3,
              color: warnaBatang,
              backgroundColor: const Color(0xFFE6E8EA),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                LabelStatus(r.status.label, warnaPenetrasi(r.status)),
                Text(
                  'Penetrasi ${persenPenetrasi(r.penetrasiPersen)}',
                  style: t.bodySmall,
                ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              '${r.customerAktif} dari ${r.jumlahCustomer} customer aktif · potensi ${r.potensi} · kontribusi ${persen(r.kontribusiPersen)}',
              style: t.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
