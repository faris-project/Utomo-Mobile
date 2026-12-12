import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'absensi_page.dart';
import 'beranda_peran.dart';
import 'customer_page.dart';
import 'dashboard_manajemen.dart';
import 'format.dart';
import 'home_shell.dart';
import 'komponen.dart';
import 'pesanan_list.dart';
import 'theme.dart';

Widget muatBagian<T>(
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

Future<void> bukaDaftarCustomer(
  BuildContext context,
  WidgetRef ref,
  CustomerFilter f, {
  bool tombolPesan = false,
}) async {
  final filter = ref.read(filterProvider.notifier)..set(f);
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: const Text('Customer')),
        body: CustomerPage(tombolPesan: tombolPesan),
      ),
    ),
  );
  filter.reset(); // filter ini milik Beranda, jangan terbawa ke tab Customer
}

void bukaDaftarPesanan(BuildContext context, PesananStatus s) =>
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text('Pesanan ${s.label.toLowerCase()}')),
          body: PesananList(statusAwal: s),
        ),
      ),
    );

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
  ) => bukaDaftarCustomer(context, ref, f, tombolPesan: _sales);

  void _daftarPesanan(BuildContext context, PesananStatus s) =>
      bukaDaftarPesanan(context, s);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final go = ref.read(navMenuProvider.notifier).go;

    final kartu = <Widget>[
      BagianBeranda(
        judul: 'Pesanan',
        onTap: () => go('Pesanan'),
        child: muatBagian<List<Pesanan>>(
          ref.watch(pesananProvider),
          'pesanan',
          () => ref.invalidate(pesananProvider),
          (list) {
            if (list.isEmpty) {
              return Text('Belum ada pesanan.', style: t.bodySmall);
            }
            final now = DateTime.now();
            int n(PesananStatus s) => list.where((p) => p.status == s).length;
            final bulanIni = list
                .where(
                  (p) =>
                      p.status == PesananStatus.disetujui &&
                      p.terkirimAt?.year == now.year &&
                      p.terkirimAt?.month == now.month,
                )
                .fold<double>(0, (a, p) => a + p.total);
            final putus = n(PesananStatus.disetujui) + n(PesananStatus.ditolak);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                UtamaBeranda(
                  nilai: rupiah(bulanIni),
                  keterangan:
                      'terkirim bulan ini'
                      '${putus == 0 ? '' : ' · ${persen(n(PesananStatus.disetujui) / putus * 100)} dari $putus pesanan yang diputuskan'}',
                ),
                DaftarBeranda([
                  for (final s in PesananStatus.values)
                    BarisAngka(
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
      BagianBeranda(
        judul: 'Customer',
        onTap: () => go('Customer'),
        child: muatBagian<List<Customer>>(
          ref.watch(customersProvider),
          'customer',
          () => ref.invalidate(customersProvider),
          (list) {
            if (list.isEmpty) {
              return Text('Belum ada customer.', style: t.bodySmall);
            }
            final potensi = list.fold<double>(0, (a, c) => a + c.potensiOmzet);
            int n(CustomerStatus s) => list.where((c) => c.status == s).length;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                UtamaBeranda(
                  nilai: '${n(CustomerStatus.aktif)} aktif',
                  keterangan:
                      'dari ${list.length} customer · potensi ${rupiah(potensi)}/bln',
                ),
                DaftarBeranda([
                  for (final s in CustomerStatus.values)
                    BarisAngka(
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
    ];

    if (profile.role.dashboardKomprehensif) {
      return DashboardManajemen(profile: profile, rincian: kartu);
    }

    return KolomTengah(
      lebarMaks: 900,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const CatatanDataUji(),
          if (profile.role.bisaAbsen) const AbsensiCard(),
          GrafikPeran(role: profile.role),
          ...kartu,
        ],
      ),
    );
  }
}

/// Judul bagian yang bisa diketuk untuk membuka halaman penuhnya.
class BagianBeranda extends StatelessWidget {
  const BagianBeranda({
    super.key,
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
class UtamaBeranda extends StatelessWidget {
  const UtamaBeranda({
    super.key,
    required this.nilai,
    required this.keterangan,
  });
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

class DaftarBeranda extends StatelessWidget {
  const DaftarBeranda(this.baris, {super.key});
  final List<Widget> baris;

  @override
  Widget build(BuildContext context) => KartuHidup(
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

class BarisAngka extends StatelessWidget {
  const BarisAngka({
    super.key,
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
