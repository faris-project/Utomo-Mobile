import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import 'format.dart';
import 'komponen.dart';

class SalesPage extends ConsumerWidget {
  const SalesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(salesStatProvider);
    return data.when(
      loading: () => const RangkaDaftar(),
      error: (e, _) => StatusError(
        apa: 'monitoring sales',
        error: e,
        onCoba: () => ref.invalidate(salesStatProvider),
      ),
      data: (rows) => rows.isEmpty
          ? const StatusKosong(
              judul: 'Belum ada sales',
              pesan: 'Cabang ini belum punya user dengan peran sales. Kinerja tampil setelah sales ditambahkan.',
            )
          : KolomTengah(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const CatatanDataUji(),
                  Text(
                    'Kinerja sales — 30 hari terakhir',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  for (final s in rows) ...[
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    s.sales,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                ),
                                Text(
                                  rupiah(s.omzet),
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 20,
                              runSpacing: 6,
                              children: [
                                _Angka('Customer', '${s.jumlahCustomer}'),
                                _Angka('Kunjungan', '${s.kunjunganTotal}'),
                                _Angka('Valid (≤100 m)', '${s.kunjunganValid}'),
                              ],
                            ),
                            const SizedBox(height: 12),
                            LinearProgressIndicator(
                              value: s.jumlahCustomer == 0
                                  ? 0
                                  : s.customerDikunjungi / s.jumlahCustomer,
                              minHeight: 8,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${s.customerDikunjungi} customer dikunjungi · ${s.customerBelumDikunjungi} belum',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Text(
                    'Omzet = penjualan 6 bulan terakhir dari customer yang dipegang sales.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
    );
  }
}

class _Angka extends StatelessWidget {
  const _Angka(this.label, this.nilai);
  final String label;
  final String nilai;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(nilai, style: Theme.of(context).textTheme.titleMedium),
      Text(label, style: Theme.of(context).textTheme.bodySmall),
    ],
  );
}
