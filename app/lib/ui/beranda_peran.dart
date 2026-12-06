import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../models/ringkasan.dart';
import '../providers.dart';
import 'beranda_page.dart';
import 'dashboard_manajemen.dart';
import 'grafik.dart';
import 'home_shell.dart';
import 'gagal_kirim.dart';
import 'retensi.dart';

/// Grafik di atas Beranda untuk peran non-manajerial. Sales melihat omzet dan alur pesanannya
/// sendiri, inventory melihat antrean gudang, kurir melihat tujuan pengirimannya. Cakupan data
/// sudah dibatasi RLS; di sini hanya menyusunnya.
class GrafikPeran extends ConsumerWidget {
  const GrafikPeran({super.key, required this.role});
  final UserRole role;

  @override
  Widget build(BuildContext context, WidgetRef ref) => switch (role) {
    UserRole.sales => const _GrafikSales(),
    UserRole.inventory => const _GrafikGudang(),
    UserRole.miles => const _GrafikKurir(),
    _ => const SizedBox.shrink(),
  };
}

class _GrafikSales extends ConsumerWidget {
  const _GrafikSales();

  @override
  Widget build(BuildContext context, WidgetRef ref) => Column(
    children: [
      const KartuPermintaanPulang(),
      // Retensi paling atas: tujuan utama sales adalah menjaga customer tetap order.
      KartuRetensi(
        pindah: () => ref.read(navMenuProvider.notifier).go('Customer'),
      ),
      muatBagian<List<Pesanan>>(
        ref.watch(pesananProvider),
        'pesanan',
        () => ref.invalidate(pesananProvider),
        (list) {
          if (list.isEmpty) return const SizedBox.shrink();
          final r = RingkasanPesanan.hitung(list, DateTime.now());
          return Column(
            children: [
              KpiRingkasan(r: r),
              DuaKolom(
                kiri: KartuTren(tren: r.tren),
                kanan: KartuAlur(r: r, lihatPengiriman: false),
              ),
            ],
          );
        },
      ),
    ],
  );
}

class _GrafikGudang extends ConsumerWidget {
  const _GrafikGudang();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final go = ref.read(navMenuProvider.notifier).go;
    final pesanan = ref.watch(pesananProvider).value;
    final siap = ref.watch(siapKirimProvider).value;
    final kirim = ref.watch(pengirimanProvider).value;
    final retur = ref.watch(returProvider).value;
    if (pesanan == null) return const SizedBox.shrink();
    final r = RingkasanPesanan.hitung(pesanan, DateTime.now());
    final dijalan = kirim == null
        ? 0
        : [
            for (final g in kirim)
              if (g.status == PengirimanStatus.berangkat)
                for (final s in g.stops)
                  if (s.status == StopStatus.menunggu) s,
          ].length;
    final pulang = retur?.where((x) => !x.diterima).length ?? 0;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: KartuGrafik(
        judul: 'Antrean gudang',
        keterangan: 'Dari disetujui sampai barang di jalan. Ketuk satu tahap untuk membukanya.',
        child: DiagramAlur(
          tahap: [
            TahapAlur(
              label: 'Perlu disiapkan',
              jumlah: r.perluDisiapkan.length,
              catatan: r.perluDisiapkan.isEmpty
                  ? null
                  : 'tertua ${umurPesanan(r.perluDisiapkan.first.tanggal)}',
              onTap: () => bukaPerluSiapkan(context),
            ),
            TahapAlur(
              label: 'Siap angkut, belum dijadwalkan',
              jumlah: siap?.length ?? 0,
              onTap: () => go('Pengiriman'),
            ),
            TahapAlur(
              label: 'Dalam perjalanan',
              jumlah: dijalan,
              onTap: () => go('Pengiriman'),
            ),
            TahapAlur(
              label: 'Barang pulang, menunggu diterima',
              jumlah: pulang,
              onTap: () => go('Pengiriman'),
            ),
          ],
        ),
      ),
    );
  }
}

class _GrafikKurir extends ConsumerWidget {
  const _GrafikKurir();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final go = ref.read(navMenuProvider.notifier).go;
    final kirim = ref.watch(pengirimanProvider).value;
    if (kirim == null) return const SizedBox.shrink();
    final batas = DateTime.now().subtract(const Duration(days: 30));
    int hitung(bool Function(Pengiriman g, PengirimanStop s) ok) => [
      for (final g in kirim)
        for (final s in g.stops)
          if (ok(g, s)) s,
    ].length;
    final dimuat = hitung(
      (g, s) =>
          g.status == PengirimanStatus.disiapkan &&
          s.status == StopStatus.menunggu,
    );
    final dijalan = hitung(
      (g, s) =>
          g.status == PengirimanStatus.berangkat &&
          s.status == StopStatus.menunggu,
    );
    final terkirim = hitung(
      (g, s) => s.status == StopStatus.terkirim && g.dibuat.isAfter(batas),
    );
    final gagal = hitung(
      (g, s) => s.status == StopStatus.gagal && g.dibuat.isAfter(batas),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: KartuGrafik(
        judul: 'Tujuan pengiriman Anda',
        keterangan: 'Terkirim dan gagal dihitung 30 hari terakhir.',
        child: DiagramAlur(
          tahap: [
            TahapAlur(
              label: 'Menunggu dimuat',
              jumlah: dimuat,
              onTap: () => go('Pengiriman'),
            ),
            TahapAlur(
              label: 'Sedang di jalan',
              jumlah: dijalan,
              onTap: () => go('Pengiriman'),
            ),
            TahapAlur(
              label: 'Terkirim',
              jumlah: terkirim,
              onTap: () => go('Pengiriman'),
            ),
            TahapAlur(
              label: 'Gagal',
              jumlah: gagal,
              onTap: () => go('Pengiriman'),
            ),
          ],
        ),
      ),
    );
  }
}
