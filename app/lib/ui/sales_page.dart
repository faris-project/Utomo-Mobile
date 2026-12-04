import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';
import 'theme.dart';

/// Kinerja sales 30 hari terakhir: satu baris per sales, diurutkan dari omzet terbesar.
class SalesPage extends ConsumerWidget {
  const SalesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(salesStatProvider);
    final t = Theme.of(context).textTheme;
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
        final urut = [...rows]..sort((a, b) => b.omzet.compareTo(a.omzet));
        return KolomTengah(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Kinerja sales, 30 hari terakhir', style: t.titleMedium),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: [
                    for (var i = 0; i < urut.length; i++) ...[
                      if (i > 0) const Divider(),
                      _BarisSales(stat: urut[i]),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Omzet = penjualan 6 bulan terakhir dari customer yang dipegang sales. '
                'Kunjungan valid = check-in dalam radius 100 m dari customer.',
                style: t.bodySmall,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BarisSales extends StatelessWidget {
  const _BarisSales({required this.stat});
  final SalesStat stat;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final s = stat;
    final cakupan = s.jumlahCustomer == 0
        ? 0.0
        : s.customerDikunjungi / s.jumlahCustomer;
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(s.sales, style: t.titleSmall)),
              Text(rupiah(s.omzet), style: t.titleSmall),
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
        ],
      ),
    );
  }
}
