import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'home_shell.dart';
import 'theme.dart';

class AnalisaPage extends ConsumerWidget {
  const AnalisaPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(analisaProvider);
    return data.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Gagal memuat analisa: $e')),
      data: (rows) => rows.isEmpty
          ? const Center(child: Text('Belum ada wilayah untuk cabang ini.'))
          : _Isi(rows: rows),
    );
  }
}

class _Isi extends ConsumerWidget {
  const _Isi({required this.rows});
  final List<WilayahStat> rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final totalCustomer = rows.fold<int>(0, (a, r) => a + r.jumlahCustomer);
    final totalAktif = rows.fold<int>(0, (a, r) => a + r.customerAktif);
    final totalOmzet = rows.fold<double>(0, (a, r) => a + r.omzet);
    final belum = rows.where((r) => r.status == StatusPenetrasi.belumTergarap).length;
    final kosong = rows.where((r) => r.jumlahCustomer == 0).length;
    final prioritas = rows.where((r) => r.skorPrioritas != null).take(5).toList(); // sudah urut skor
    final byOmzet = [...rows]..sort((a, b) => b.omzet.compareTo(a.omzet));

    return ListView(padding: const EdgeInsets.all(16), children: [
      Wrap(spacing: 12, runSpacing: 12, children: [
        _Kartu('Customer', '$totalCustomer', '$totalAktif aktif', Icons.storefront_outlined),
        _Kartu('Omzet (6 bln)', rupiah(totalOmzet), 'semua kecamatan', Icons.payments_outlined),
        _Kartu('Belum tergarap', '$belum', 'dari ${rows.length} kecamatan', Icons.flag_outlined,
            warna: warnaPenetrasi(StatusPenetrasi.belumTergarap)),
        _Kartu('Kecamatan kosong', '$kosong', 'belum ada customer', Icons.location_off_outlined),
      ]),
      const SizedBox(height: 24),
      Text('Prioritas ekspansi', style: Theme.of(context).textTheme.titleMedium),
      Text(
        'Skor = 60% belum tergarap + 40% ukuran potensi. Kandidat tambah sales / subdistributor.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
      const SizedBox(height: 8),
      for (final r in prioritas)
        Card(
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: warnaPenetrasi(r.status),
              child: Text('${r.skorPrioritas?.round()}', style: const TextStyle(color: Colors.white, fontSize: 13)),
            ),
            title: Text(r.insight),
            trailing: const Icon(Icons.map_outlined),
            onTap: () {
              ref.read(filterProvider.notifier).set(CustomerFilter(kecamatan: r.kecamatan));
              ref.read(navIndexProvider.notifier).go(0);
            },
          ),
        ),
      const SizedBox(height: 24),
      Text('Omzet per kecamatan', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 12),
      SizedBox(height: 260, child: _GrafikOmzet(rows: byOmzet.take(10).toList())),
      const SizedBox(height: 24),
      Text('Semua kecamatan', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 8),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: DataTable(
          columnSpacing: 20,
          columns: const [
            DataColumn(label: Text('Kecamatan')),
            DataColumn(label: Text('Customer'), numeric: true),
            DataColumn(label: Text('Aktif'), numeric: true),
            DataColumn(label: Text('Potensi'), numeric: true),
            DataColumn(label: Text('Penetrasi'), numeric: true),
            DataColumn(label: Text('Omzet'), numeric: true),
            DataColumn(label: Text('Kontribusi'), numeric: true),
            DataColumn(label: Text('Status')),
          ],
          rows: [
            for (final r in byOmzet)
              DataRow(cells: [
                DataCell(Text(r.kecamatan)),
                DataCell(Text('${r.jumlahCustomer}')),
                DataCell(Text('${r.customerAktif}')),
                DataCell(Text('${r.potensi}')),
                DataCell(Text(persen(r.penetrasiPersen))),
                DataCell(Text(rupiah(r.omzet))),
                DataCell(Text(persen(r.kontribusiPersen))),
                DataCell(Text(r.status.label, style: TextStyle(color: warnaPenetrasi(r.status), fontWeight: FontWeight.w600))),
              ]),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Text(
        'Penetrasi = customer aktif ÷ potensi target. Ambang: tergarap ≥ 60%, berkembang ≥ 25%.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ]);
  }
}

class _Kartu extends StatelessWidget {
  const _Kartu(this.judul, this.nilai, this.catatan, this.ikon, {this.warna});
  final String judul;
  final String nilai;
  final String catatan;
  final IconData ikon;
  final Color? warna;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 170,
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(ikon, size: 18, color: warna),
                const SizedBox(width: 6),
                Expanded(child: Text(judul, style: Theme.of(context).textTheme.labelMedium)),
              ]),
              const SizedBox(height: 6),
              Text(nilai, style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: warna)),
              Text(catatan, style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        ),
      );
}

class _GrafikOmzet extends StatelessWidget {
  const _GrafikOmzet({required this.rows});
  final List<WilayahStat> rows;

  @override
  Widget build(BuildContext context) {
    final maks = rows.fold<double>(0, (a, r) => r.omzet > a ? r.omzet : a);
    if (maks == 0) return const Center(child: Text('Belum ada data omzet.'));
    return BarChart(BarChartData(
      maxY: maks * 1.1,
      gridData: const FlGridData(drawVerticalLine: false),
      borderData: FlBorderData(show: false),
      barTouchData: BarTouchData(
        touchTooltipData: BarTouchTooltipData(
          getTooltipItem: (g, _, rod, _) =>
              BarTooltipItem('${rows[g.x].kecamatan}\n${rupiah(rod.toY)}', const TextStyle(color: Colors.white)),
        ),
      ),
      titlesData: FlTitlesData(
        topTitles: const AxisTitles(),
        rightTitles: const AxisTitles(),
        leftTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 64,
            getTitlesWidget: (v, meta) => v == meta.max
                ? const SizedBox.shrink()
                : Text(rupiah(v), style: const TextStyle(fontSize: 10)),
          ),
        ),
        bottomTitles: AxisTitles(
          sideTitles: SideTitles(
            showTitles: true,
            reservedSize: 56,
            getTitlesWidget: (v, _) => Padding(
              padding: const EdgeInsets.only(top: 6),
              child: RotatedBox(
                quarterTurns: 3,
                child: Text(rows[v.toInt()].kecamatan, style: const TextStyle(fontSize: 10)),
              ),
            ),
          ),
        ),
      ),
      barGroups: [
        for (var i = 0; i < rows.length; i++)
          BarChartGroupData(x: i, barRods: [
            BarChartRodData(
              toY: rows[i].omzet,
              width: 18,
              color: Theme.of(context).colorScheme.primary,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
            ),
          ]),
      ],
    ));
  }
}
