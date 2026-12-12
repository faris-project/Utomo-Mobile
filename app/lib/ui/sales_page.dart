import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/belanja.dart';
import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';
import 'retensi.dart';
import 'theme.dart';

enum _Urut {
  omzet('Omzet'),
  kunjungan('Kunjungan'),
  retensi('Retensi');

  const _Urut(this.label);
  final String label;
}

/// Kinerja sales 30 hari terakhir. Urutan bisa diganti (omzet, kunjungan, atau customer
/// yang terlambat order), dan ketuk satu sales untuk melihat customernya yang perlu dihubungi.
class SalesPage extends ConsumerStatefulWidget {
  const SalesPage({super.key});

  @override
  ConsumerState<SalesPage> createState() => _SalesPageState();
}

class _SalesPageState extends ConsumerState<SalesPage> {
  _Urut _urut = _Urut.omzet;

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(salesStatProvider);
    final t = Theme.of(context).textTheme;
    final customers = ref.watch(customersProvider).value ?? const <Customer>[];
    final belanja = ref.watch(belanjaProvider).value ?? const {};
    // Customer tiap sales dengan status retensinya.
    final milik = <String, List<(Customer, BelanjaCustomer)>>{};
    for (final c in customers) {
      final id = c.salesId;
      if (id == null) continue;
      (milik[id] ??= []).add((
        c,
        belanja[c.id] ?? BelanjaCustomer.kosong(c.id),
      ));
    }
    int terlambat(String id) =>
        milik[id]
            ?.where((e) => e.$2.status == StatusRetensi.terlambat)
            .length ??
        0;
    return data.when(
      loading: () => const RangkaDaftar(),
      error: (e, _) => StatusError(
        apa: 'monitoring sales',
        error: e,
        onCoba: () => ref.invalidate(salesStatProvider),
      ),
      data: (rows) {
        if (rows.isEmpty) {
          return const StatusKosong(
            judul: 'Belum ada sales',
            pesan: 'Cabang ini belum punya user dengan peran sales. Kinerja tampil setelah sales ditambahkan.',
          );
        }
        final urut = [...rows]
          ..sort(
            (a, b) => switch (_urut) {
              _Urut.omzet => b.omzet.compareTo(a.omzet),
              _Urut.kunjungan => b.kunjunganValid.compareTo(a.kunjunganValid),
              _Urut.retensi => terlambat(
                b.salesId,
              ).compareTo(terlambat(a.salesId)),
            },
          );
        return KolomTengah(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Kinerja sales, 30 hari terakhir', style: t.titleMedium),
              const SizedBox(height: 8),
              SegmentedButton<_Urut>(
                showSelectedIcon: false,
                segments: [
                  for (final u in _Urut.values)
                    ButtonSegment(value: u, label: Text(u.label)),
                ],
                selected: {_urut},
                onSelectionChanged: (v) => setState(() => _urut = v.first),
              ),
              const SizedBox(height: 4),
              Text(
                'Urut menurut ${_urut.label.toLowerCase()}.',
                style: t.bodySmall,
              ),
              const SizedBox(height: 8),
              KartuHidup(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < urut.length; i++) ...[
                      if (i > 0) const Divider(),
                      _BarisSales(
                        stat: urut[i],
                        terlambat: terlambat(urut[i].salesId),
                        onTap: () => _buka(
                          context,
                          urut[i],
                          milik[urut[i].salesId] ?? const [],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Omzet = penjualan 6 bulan terakhir dari customer yang dipegang sales. '
                'Kunjungan valid = check-in dalam radius 100 m dari customer. '
                'Terlambat = customer yang sudah melewati 1,5 kali jeda order biasanya.',
                style: t.bodySmall,
              ),
            ],
          ),
        );
      },
    );
  }

  void _buka(
    BuildContext context,
    SalesStat s,
    List<(Customer, BelanjaCustomer)> milik,
  ) {
    final t = Theme.of(context).textTheme;
    final perlu = milik.where((e) => e.$2.status.perluDihubungi).toList()
      ..sort((a, b) => bandingRetensi(a.$2, b.$2));
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.8,
          ),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(0, 0, 0, 16),
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Text(s.sales, style: t.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text(
                  perlu.isEmpty
                      ? 'Tidak ada customer ${s.sales} yang perlu dihubungi.'
                      : '${perlu.length} dari ${milik.length} customer perlu dihubungi.',
                  style: t.bodySmall,
                ),
              ),
              for (final e in perlu)
                BarisRetensi(customer: e.$1, b: e.$2, tampilSales: false),
            ],
          ),
        ),
      ),
    );
  }
}

class _BarisSales extends StatelessWidget {
  const _BarisSales({
    required this.stat,
    required this.terlambat,
    required this.onTap,
  });
  final SalesStat stat;
  final int terlambat;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = stat;
    final cakupan = s.jumlahCustomer == 0
        ? 0.0
        : s.customerDikunjungi / s.jumlahCustomer;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(s.sales, style: t.titleSmall)),
                Text(rupiah(s.omzet), style: t.titleSmall),
                const Icon(Icons.chevron_right, size: 18, color: warnaNetral),
              ],
            ),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: cakupan,
              minHeight: 3,
              color: warnaBatang,
              backgroundColor: const Color(0xFFE6E8EA),
            ),
            const SizedBox(height: 6),
            Text(
              '${persen(cakupan * 100)} customer dikunjungi · '
              '${s.kunjunganValid} dari ${s.kunjunganTotal} kunjungan valid',
              style: t.bodySmall,
            ),
            if (terlambat > 0) ...[
              const SizedBox(height: 4),
              LabelStatus(
                '$terlambat customer terlambat order',
                warnaRetensi(StatusRetensi.terlambat),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
