import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../models/ringkasan.dart';
import '../providers.dart';
import 'absensi_page.dart';
import 'beranda_page.dart';
import 'format.dart';
import 'grafik.dart';
import 'home_shell.dart';
import 'komponen.dart';
import 'pesanan_detail.dart';
import 'pesanan_list.dart';
import 'gagal_kirim.dart';
import 'karyawan_page.dart';
import 'retensi.dart';
import 'theme.dart';

/// Beranda jenjang manajerial. Semakin tinggi jenjangnya, semakin luas cakupan dan semakin
/// banyak sudut pandangnya: Supervisor melihat timnya per sales, BM cabangnya per supervisor
/// dan gudang, RM cabang-cabang tugasnya dibandingkan, Owner seluruh cabang. Cakupan dibatasi
/// RLS di database; di sini hanya menyusun apa yang sudah boleh dibaca peran itu.
class DashboardManajemen extends ConsumerWidget {
  const DashboardManajemen({
    super.key,
    required this.profile,
    required this.rincian,
  });
  final Profile profile;

  /// Kartu Pesanan dan Customer dari Beranda biasa, tetap tersedia sebagai jalan ke daftar rinci.
  final List<Widget> rincian;

  UserRole get _role => profile.role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final go = ref.read(navMenuProvider.notifier).go;
    final lintasCabang =
        _role == UserRole.regionalManager || _role == UserRole.owner;
    return KolomTengah(
      lebarMaks: 1100,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const CatatanDataUji(),
          const Align(
            alignment: Alignment.centerLeft,
            child: FilterCabang(inset: 0),
          ),
          if (_role == UserRole.owner) const KartuPermintaanPulang(),
          if (_role == UserRole.owner)
            KartuPermintaanHr(
              buka: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Data karyawan')),
                    body: const KaryawanPage(),
                  ),
                ),
              ),
            ),
          if (_role.bisaAbsen) const AbsensiCard(),
          _Cakupan(profile: profile),
          muatBagian<List<Pesanan>>(
            ref.watch(pesananProvider),
            'pesanan',
            () => ref.invalidate(pesananProvider),
            (list) {
              final r = RingkasanPesanan.hitung(list, DateTime.now());
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  KpiRingkasan(r: r),
                  // Supervisor menjaga customer timnya, jadi retensi didahulukan; atasannya
                  // melihat grafik omzet dulu lalu retensi.
                  if (_role == UserRole.supervisor)
                    KartuRetensi(pindah: () => go('Customer')),
                  DuaKolom(
                    kiri: KartuTren(tren: r.tren),
                    kanan: KartuAlur(r: r),
                  ),
                  if (lintasCabang) _OmzetCabang(pesanan: list),
                  if (_role != UserRole.supervisor)
                    KartuRetensi(pindah: () => go('Customer')),
                  _Perhatian(role: _role, r: r),
                  if (_role == UserRole.branchManager)
                    _PerSupervisor(pesanan: list),
                  if (lintasCabang) _PerCabang(pesanan: list),
                  if (lintasCabang) _PerProvinsi(pesanan: list),
                  if (_role == UserRole.branchManager ||
                      _role == UserRole.owner)
                    _AlurGudang(r: r, role: _role),
                  if (_role == UserRole.supervisor ||
                      _role == UserRole.branchManager)
                    _KinerjaSalesTim(pesanan: list)
                  else
                    const _KinerjaSalesTop(),
                ],
              );
            },
          ),
          if (_role != UserRole.supervisor) const _KinerjaCabang(),
          Text('Rincian', style: Theme.of(context).textTheme.labelMedium),
          const SizedBox(height: 4),
          ...rincian,
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: TextButton(
              onPressed: () => go('Pesanan'),
              child: const Text('Buka semua pesanan'),
            ),
          ),
        ],
      ),
    );
  }
}

/// Satu baris yang menyebut apa yang sedang dilihat, supaya angka di bawahnya tidak ambigu.
class _Cakupan extends ConsumerWidget {
  const _Cakupan({required this.profile});
  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final cabang = ref.watch(cabangProvider).value ?? const <Cabang>[];
    final tim = ref.watch(strukturTimProvider).value ?? const <AnggotaTim>[];
    final sales = tim.where((a) => a.role == UserRole.sales).length;
    final dipilih = ref.watch(cabangFilterProvider);
    final cabangDipilih = cabang.where((c) => c.id == dipilih).firstOrNull;
    final teks = cabangDipilih != null
        ? 'Cabang ${cabangDipilih.nama}'
              '${cabangDipilih.provinsi == null ? '' : ' · ${cabangDipilih.provinsi}'}'
        : switch (profile.role) {
            UserRole.supervisor =>
              'Tim Anda${sales == 0 ? '' : ' · $sales sales'}',
            UserRole.branchManager =>
              'Cabang ${cabang.where((c) => c.id == profile.cabangId).map((c) => c.nama).firstOrNull ?? ''}'
                      '${sales == 0 ? '' : ' · $sales sales'}'
                  .trim(),
            UserRole.regionalManager =>
              cabang.isEmpty
                  ? 'Cabang yang Anda kelola'
                  : '${cabang.length} cabang yang Anda kelola',
            _ =>
              cabang.isEmpty
                  ? 'Semua cabang'
                  : 'Semua cabang (${cabang.length})',
          };
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(teks, style: t.titleMedium),
    );
  }
}

/// Dua kolom di layar lebar, bertumpuk di layar sempit.
class DuaKolom extends StatelessWidget {
  const DuaKolom({super.key, required this.kiri, required this.kanan});
  final Widget kiri;
  final Widget kanan;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: LayoutBuilder(
      builder: (context, c) => c.maxWidth >= 760
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 3, child: kiri),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: kanan),
              ],
            )
          : Column(children: [kiri, const SizedBox(height: 16), kanan]),
    ),
  );
}

/// Tiga angka utama bulan ini. Omzet diakui saat terkirim; pesanan masuk dihitung dari
/// persetujuan penuh, jadi keduanya bisa berbeda.
class KpiRingkasan extends ConsumerWidget {
  const KpiRingkasan({super.key, required this.r});
  final RingkasanPesanan r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final putus = r.persenDisetujui;
    final omzet = KartuAngka(
      urutan: 0,
      label: 'Omzet terkirim bulan ini',
      nilai: rupiah(r.omzetBulanIni),
      perubahan: r.perubahanPersen,
      keterangan: r.perubahanPersen == null
          ? 'belum ada pembanding bulan lalu · ${r.terkirimBulanIni} pesanan terkirim'
          : '${r.terkirimBulanIni} pesanan terkirim',
      garis: [for (final o in r.tren) o.omzet],
      utama: true,

      onTap: () => ref.read(navMenuProvider.notifier).go('Pesanan'),
    );
    final masuk = KartuAngka(
      urutan: 1,
      label: 'Pesanan masuk bulan ini',
      nilai: '${r.disetujuiBulanIni}',
      keterangan:
          '${rupiah(r.nilaiMasukBulanIni)}'
          '${putus == null ? '' : ' · ${persen(putus)} dari yang diputuskan disetujui'}',
      onTap: () => bukaDaftarPesanan(context, PesananStatus.disetujui),
    );
    final menunggu = KartuAngka(
      urutan: 2,
      label: 'Menunggu persetujuan',
      nilai: '${r.totalMenunggu}',
      keterangan: r.macet.isEmpty
          ? 'tidak ada yang macet'
          : '${r.macet.length} macet lebih dari $hariMacet hari',
      onTap: () => bukaDaftarPesanan(context, PesananStatus.diajukan),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: LayoutBuilder(
        builder: (context, c) => c.maxWidth >= 760
            ? IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(flex: 5, child: omzet),
                    const SizedBox(width: 16),
                    Expanded(flex: 4, child: masuk),
                    const SizedBox(width: 16),
                    Expanded(flex: 4, child: menunggu),
                  ],
                ),
              )
            : Column(
                children: [
                  omzet,
                  const SizedBox(height: 12),
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: masuk),
                        const SizedBox(width: 12),
                        Expanded(child: menunggu),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class KartuTren extends StatelessWidget {
  const KartuTren({super.key, required this.tren});
  final List<OmzetBulan> tren;

  @override
  Widget build(BuildContext context) {
    // Bulan kosong sebelum pesanan pertama dibuang (sisakan enam bulan) supaya batang
    // yang ada tidak tenggelam di antara nol.
    final awal = tren.indexWhere((o) => o.omzet > 0);
    final mulai = awal < 0
        ? 0
        : awal.clamp(0, tren.length - 6 < 0 ? 0 : tren.length - 6);
    final tampil = tren.sublist(mulai);
    return KartuGrafik(
      judul: 'Omzet terkirim per bulan',
      keterangan:
          '${tampil.length} bulan terakhir. Sentuh atau arahkan ke satu bulan.',
      child: GrafikTren(tren: tampil),
    );
  }
}

class KartuAlur extends ConsumerWidget {
  const KartuAlur({super.key, required this.r, this.lihatPengiriman = true});
  final RingkasanPesanan r;

  /// Sales tidak punya menu Pengiriman; tahap siap angkut membuka daftar pesanannya.
  final bool lihatPengiriman;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final go = ref.read(navMenuProvider.notifier).go;
    return KartuGrafik(
      judul: 'Alur pesanan',
      keterangan:
          'Posisi pesanan saat ini. Ketuk satu tahap untuk melihat daftarnya.',
      child: DiagramAlur(
        tahap: [
          TahapAlur(
            label: 'Menunggu persetujuan',
            jumlah: r.totalMenunggu,
            catatan:
                'BM ${r.menunggu[0]} · RM ${r.menunggu[1]} · Owner ${r.menunggu[2]}',
            onTap: () => bukaDaftarPesanan(context, PesananStatus.diajukan),
          ),
          TahapAlur(
            label: 'Perlu disiapkan',
            jumlah: r.perluDisiapkan.length,
            catatan: r.perluDisiapkan.isEmpty
                ? null
                : 'tertua ${umurPesanan(r.perluDisiapkan.first.tanggal)}',
            onTap: () => bukaPerluSiapkan(context),
          ),
          TahapAlur(
            label: 'Siap angkut',
            jumlah: r.siapAngkut,
            onTap: () => go(lihatPengiriman ? 'Pengiriman' : 'Pesanan'),
          ),
          TahapAlur(
            label: 'Terkirim bulan ini',
            jumlah: r.terkirimBulanIni,
            onTap: () => go('Pesanan'),
          ),
        ],
      ),
    );
  }
}

void bukaPerluSiapkan(BuildContext context) => Navigator.of(context).push<void>(
  MaterialPageRoute(
    builder: (_) => Scaffold(
      appBar: AppBar(title: const Text('Perlu disiapkan')),
      body: const PesananList(perluSiapAwal: true),
    ),
  ),
);

/// Huruf pertama saja yang dikecilkan, supaya singkatan peran (BM, RM) tetap kapital.
String _kecilAwal(String s) =>
    s.isEmpty ? s : s[0].toLowerCase() + s.substring(1);

String umurPesanan(DateTime t) {
  final h = DateTime.now().difference(t).inDays;
  return h <= 0 ? 'hari ini' : '$h hari lalu';
}

/// Hal yang menunggu keputusan atau tindakan, hanya yang angkanya bukan nol.
class _Perhatian extends StatelessWidget {
  const _Perhatian({required this.role, required this.r});
  final UserRole role;
  final RingkasanPesanan r;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final tahap = switch (role) {
      UserRole.branchManager => 0,
      UserRole.regionalManager => 1,
      UserRole.owner => 2,
      _ => null,
    };
    final milikSaya = tahap == null ? 0 : r.menunggu[tahap];
    final batalSaya = [
      for (final p in r.menungguBatal)
        if (role == UserRole.owner || role == p.giliranPutusBatal) p,
    ];
    final baris = <Widget>[
      if (tahap != null && milikSaya > 0)
        BarisAngka(
          label: 'Menunggu persetujuan Anda',
          warna: warnaPesanan(PesananStatus.diajukan),
          nilai: '$milikSaya',
          catatan: 'ketuk untuk menyetujui atau menolak',
          onTap: () => bukaDaftarPesanan(context, PesananStatus.diajukan),
        ),
      if (tahap == null && r.totalMenunggu > 0)
        BarisAngka(
          label: 'Pesanan tim menunggu persetujuan',
          warna: warnaPesanan(PesananStatus.diajukan),
          nilai: '${r.totalMenunggu}',
          catatan: 'BM, RM, lalu Owner yang memutuskan',
          onTap: () => bukaDaftarPesanan(context, PesananStatus.diajukan),
        ),
      if (batalSaya.isNotEmpty)
        BarisAngka(
          label: 'Pembatalan menunggu keputusan Anda',
          warna: warnaPesanan(PesananStatus.dibatalkan),
          nilai: '${batalSaya.length}',
          catatan:
              'tertua: ${batalSaya.first.customerNama}, diajukan '
              '${batalSaya.first.pembatalan!.nama ?? batalSaya.first.pembatalan!.peran.label}',
          onTap: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) => PesananDetail(id: batalSaya.first.id),
            ),
          ),
        ),
      if (r.macet.isNotEmpty)
        BarisAngka(
          label: 'Macet lebih dari $hariMacet hari',
          warna: warnaPesanan(PesananStatus.ditolak),
          nilai: '${r.macet.length}',
          catatan:
              'tertua: ${r.macet.first.customerNama}, ${umurPesanan(r.macet.first.tanggal)} '
              '(${_kecilAwal(r.macet.first.labelStatus)})',
          onTap: () => bukaDaftarPesanan(context, PesananStatus.diajukan),
        ),
      // BM dan Owner sudah punya bagian Gudang yang memuat angka ini.
      if (r.perluDisiapkan.isNotEmpty &&
          (role == UserRole.supervisor || role == UserRole.regionalManager))
        BarisAngka(
          label: 'Menunggu inventory menyiapkan',
          warna: warnaPesanan(PesananStatus.disetujui),
          nilai: '${r.perluDisiapkan.length}',
          catatan: 'tertua: ${umurPesanan(r.perluDisiapkan.first.tanggal)}',
          onTap: () => bukaPerluSiapkan(context),
        ),
    ];
    return BagianBeranda(
      judul: 'Perlu perhatian',
      onTap: () => bukaDaftarPesanan(context, PesananStatus.diajukan),
      child: baris.isEmpty
          ? Text(
              'Tidak ada pesanan yang menunggu keputusan atau tertahan.',
              style: t.bodySmall,
            )
          : DaftarBeranda(baris),
    );
  }
}

/// Satu unit pembanding (sales, supervisor, atau cabang) dengan batang proporsi omzetnya.
class _BarisBanding extends StatefulWidget {
  const _BarisBanding({
    required this.nama,
    required this.omzet,
    required this.maks,
    required this.catatan,
    required this.onTap,
  });
  final String nama;
  final double omzet;
  final double maks;
  final String catatan;
  final VoidCallback onTap;

  @override
  State<_BarisBanding> createState() => _BarisBandingState();
}

class _BarisBandingState extends State<_BarisBanding> {
  bool _sorot = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return MouseRegion(
      onEnter: (_) => setState(() => _sorot = true),
      onExit: (_) => setState(() => _sorot = false),
      child: InkWell(
        onTap: widget.onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: Text(widget.nama, style: t.bodyLarge)),
                    Text(rupiah(widget.omzet), style: t.titleSmall),
                    const Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: warnaNetral,
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                BatangProporsi(
                  nilai: widget.omzet,
                  maks: widget.maks,
                  sorot: _sorot,
                ),
                const SizedBox(height: 6),
                Text(widget.catatan, style: t.bodySmall),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _catatanUnit(RingkasanPesanan r) {
  final d = r.perubahanPersen;
  return [
    '${r.terkirimBulanIni} terkirim',
    '${r.disetujuiBulanIni} masuk',
    '${r.totalMenunggu} menunggu',
    if (r.macet.isNotEmpty) '${r.macet.length} macet',
    if (d != null) '${d >= 0 ? '+' : '-'}${persen(d.abs())} vs periode sama',
  ].join(' · ');
}

/// Bagian pembanding: [unit] menjadi baris, diurut omzet bulan ini terbesar.
class _Banding extends StatelessWidget {
  const _Banding({
    required this.judul,
    required this.kosong,
    required this.unit,
    required this.onTap,
  });
  final String judul;
  final String kosong;
  final Map<String, List<Pesanan>> unit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final hitung = {
      for (final e in unit.entries)
        e.key: RingkasanPesanan.hitung(e.value, now),
    };
    final urut = hitung.keys.toList()
      ..sort(
        (a, b) => hitung[b]!.omzetBulanIni.compareTo(hitung[a]!.omzetBulanIni),
      );
    final maks = urut.isEmpty ? 0.0 : hitung[urut.first]!.omzetBulanIni;
    return BagianBeranda(
      judul: judul,
      onTap: onTap,
      child: urut.isEmpty
          ? Text(kosong, style: Theme.of(context).textTheme.bodySmall)
          : DaftarBeranda([
              for (final k in urut)
                _BarisBanding(
                  nama: k,
                  omzet: hitung[k]!.omzetBulanIni,
                  maks: maks,
                  catatan: _catatanUnit(hitung[k]!),
                  onTap: onTap,
                ),
            ]),
    );
  }
}

/// RM dan Owner: omzet per provinsi, hanya bila kantor tersebar di lebih dari satu provinsi.
class _PerProvinsi extends ConsumerWidget {
  const _PerProvinsi({required this.pesanan});
  final List<Pesanan> pesanan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final customers = ref.watch(customersProvider).value ?? const <Customer>[];
    final cabang = ref.watch(cabangProvider).value ?? const <Cabang>[];
    final provinsi = {for (final c in cabang) c.id: c.provinsi};
    if (provinsi.values.whereType<String>().toSet().length < 2) {
      return const SizedBox.shrink();
    }
    final cabangCustomer = {for (final c in customers) c.id: c.cabangId};
    final unit = kelompokkan(
      pesanan,
      (p) => provinsi[p.cabangId ?? cabangCustomer[p.customerId]],
      lainnya: 'Provinsi belum diisi',
    );
    return _Banding(
      judul: 'Perbandingan provinsi',
      kosong: 'Belum ada data provinsi.',
      unit: unit,
      onTap: () => ref.read(navMenuProvider.notifier).go('Pesanan'),
    );
  }
}

/// Pesanan per nama cabang. Cabang pesanan diketahui dari customernya bila belum tercatat.
/// Cabang tanpa pesanan tetap ada (daftar kosong) supaya terlihat sepi, bukan hilang.
Map<String, List<Pesanan>> _pesananPerCabang(
  WidgetRef ref,
  List<Pesanan> pesanan,
) {
  final customers = ref.watch(customersProvider).value ?? const <Customer>[];
  final cabang = ref.watch(cabangProvider).value ?? const <Cabang>[];
  final namaCabang = {for (final c in cabang) c.id: c.nama};
  final cabangCustomer = {for (final c in customers) c.id: c.cabangId};
  final unit = kelompokkan(pesanan, (p) {
    final id = p.cabangId ?? cabangCustomer[p.customerId];
    return namaCabang[id] ?? id;
  }, lainnya: 'Tanpa cabang');
  for (final c in cabang) {
    unit.putIfAbsent(c.nama, () => []);
  }
  return unit;
}

/// RM dan Owner: cabang dibandingkan.
class _PerCabang extends ConsumerWidget {
  const _PerCabang({required this.pesanan});
  final List<Pesanan> pesanan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Banding(
      judul: 'Perbandingan cabang',
      kosong: 'Belum ada cabang.',
      unit: _pesananPerCabang(ref, pesanan),
      onTap: () => ref.read(navMenuProvider.notifier).go('Pesanan'),
    );
  }
}

/// RM dan Owner: satu kartu omzet per cabang untuk ditinjau sekilas, diurut dari yang terbesar.
/// Garis kecilnya enam bulan terakhir; sentuh kartu untuk menyaring Beranda ke cabang itu.
/// Tidak tampil bila hanya ada satu cabang atau Beranda sudah disaring ke satu cabang.
class _OmzetCabang extends ConsumerWidget {
  const _OmzetCabang({required this.pesanan});
  final List<Pesanan> pesanan;

  static const _bulanGaris = 6;
  static const _lebarKartu = 260.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unit = _pesananPerCabang(ref, pesanan);
    if (unit.length < 2 || ref.watch(cabangFilterProvider) != null) {
      return const SizedBox.shrink();
    }
    final idCabang = {
      for (final c in ref.watch(cabangProvider).value ?? const <Cabang>[])
        c.nama: c.id,
    };
    final now = DateTime.now();
    final hitung = {
      for (final e in unit.entries)
        e.key: RingkasanPesanan.hitung(e.value, now),
    };
    final urut = hitung.keys.toList()
      ..sort(
        (a, b) => hitung[b]!.omzetBulanIni.compareTo(hitung[a]!.omzetBulanIni),
      );
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Omzet per cabang',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 2),
          Text(
            'Terkirim bulan ini, garis $_bulanGaris bulan terakhir. Sentuh untuk melihat satu cabang.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, c) {
              final kolom = (c.maxWidth / _lebarKartu).floor().clamp(1, 4);
              final lebar = (c.maxWidth - 12 * (kolom - 1)) / kolom;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final nama in urut)
                    SizedBox(
                      width: lebar,
                      child: KartuAngka(
                        label: nama,
                        nilai: rupiah(hitung[nama]!.omzetBulanIni),
                        perubahan: hitung[nama]!.perubahanPersen,
                        keterangan:
                            '${hitung[nama]!.terkirimBulanIni} pesanan terkirim',
                        garis: [
                          for (final o in hitung[nama]!.tren.skip(
                            bulanTren - _bulanGaris,
                          ))
                            o.omzet,
                        ],
                        onTap: idCabang[nama] == null
                            ? null
                            : () => ref
                                  .read(cabangFilterProvider.notifier)
                                  .pilih(idCabang[nama]),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

/// BM: tim per supervisor. Sales tanpa supervisor dikelompokkan terpisah.
class _PerSupervisor extends ConsumerWidget {
  const _PerSupervisor({required this.pesanan});
  final List<Pesanan> pesanan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tim = ref.watch(strukturTimProvider).value ?? const <AnggotaTim>[];
    final nama = {for (final a in tim) a.id: a.nama};
    final atasan = {for (final a in tim) a.id: a.atasanId};
    final unit = kelompokkan(
      pesanan,
      (p) => atasan[p.salesId] == null
          ? null
          : 'Tim ${nama[atasan[p.salesId]] ?? '–'}',
      lainnya: 'Langsung ke BM',
    );
    for (final a in tim.where((a) => a.role == UserRole.supervisor)) {
      unit.putIfAbsent('Tim ${a.nama}', () => []);
    }
    return _Banding(
      judul: 'Tim per supervisor',
      kosong: 'Belum ada supervisor di cabang ini.',
      unit: unit,
      onTap: () => ref.read(navMenuProvider.notifier).go('Sales'),
    );
  }
}

/// Supervisor dan BM: setiap sales dengan omzet bulan ini, kunjungan, dan kehadiran hari ini.
class _KinerjaSalesTim extends ConsumerWidget {
  const _KinerjaSalesTim({required this.pesanan});
  final List<Pesanan> pesanan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final go = ref.read(navMenuProvider.notifier).go;
    final absensi = ref.watch(absensiTimProvider);
    final hadir = absensi.hasValue
        ? {
            for (final a in absensi.value!)
              if (DateUtils.isSameDay(a.tanggal, DateTime.now())) a.userId,
          }
        : null;
    return BagianBeranda(
      judul: 'Kinerja sales',
      onTap: () => go('Sales'),
      child: muatBagian<List<SalesStat>>(
        ref.watch(salesStatProvider),
        'kinerja sales',
        () => ref.invalidate(salesStatProvider),
        (rows) {
          if (rows.isEmpty) {
            return Text('Belum ada sales di cakupan ini.', style: t.bodySmall);
          }
          final now = DateTime.now();
          final omzet = {
            for (final e in kelompokkan(pesanan, (p) => p.salesId).entries)
              e.key: RingkasanPesanan.hitung(e.value, now).omzetBulanIni,
          };
          final urut = [...rows]
            ..sort(
              (a, b) =>
                  (omzet[b.salesId] ?? 0).compareTo(omzet[a.salesId] ?? 0),
            );
          final maks = omzet.values.fold<double>(0, (a, b) => a > b ? a : b);
          return DaftarBeranda([
            for (final s in urut.take(8))
              _BarisBanding(
                nama: s.sales,
                omzet: omzet[s.salesId] ?? 0,
                maks: maks,
                catatan: [
                  if (s.kunjunganTotal == 0)
                    'belum ada kunjungan 30 hari'
                  else
                    'kunjungan valid ${persen(s.kunjunganValid / s.kunjunganTotal * 100)}',
                  if (s.customerBelumDikunjungi > 0)
                    '${s.customerBelumDikunjungi} customer belum dikunjungi',
                  if (hadir != null && !hadir.contains(s.salesId))
                    'belum clock in hari ini',
                ].join(' · '),
                onTap: () => go('Sales'),
              ),
          ]);
        },
      ),
    );
  }
}

/// RM, Owner, dan BM: tiga sales dengan omzet terbesar di cakupannya.
class _KinerjaSalesTop extends ConsumerWidget {
  const _KinerjaSalesTop();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final go = ref.read(navMenuProvider.notifier).go;
    return BagianBeranda(
      judul: 'Kinerja sales',
      onTap: () => go('Sales'),
      child: muatBagian<List<SalesStat>>(
        ref.watch(salesStatProvider),
        'kinerja sales',
        () => ref.invalidate(salesStatProvider),
        (rows) {
          if (rows.isEmpty) {
            return Text('Belum ada sales di cakupan ini.', style: t.bodySmall);
          }
          final urut = [...rows]..sort((a, b) => b.omzet.compareTo(a.omzet));
          final valid = rows.fold<int>(0, (a, r) => a + r.kunjunganValid);
          final total = rows.fold<int>(0, (a, r) => a + r.kunjunganTotal);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              UtamaBeranda(
                nilai: total == 0 ? '–' : persen(valid / total * 100),
                keterangan: 'kunjungan valid, 30 hari ($valid dari $total)',
              ),
              DaftarBeranda([
                for (final s in urut.take(3))
                  BarisAngka(
                    label: s.sales,
                    nilai: rupiah(s.omzet),
                    catatan: s.jumlahCustomer == 0
                        ? 'Belum punya customer'
                        : '${persen(s.customerDikunjungi / s.jumlahCustomer * 100)} customer dikunjungi · omzet dari data penjualan',
                    onTap: () => go('Sales'),
                  ),
              ]),
            ],
          );
        },
      ),
    );
  }
}

/// BM dan Owner: dari pesanan disetujui sampai barang di jalan.
class _AlurGudang extends ConsumerWidget {
  const _AlurGudang({required this.r, required this.role});
  final RingkasanPesanan r;
  final UserRole role;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final go = ref.read(navMenuProvider.notifier).go;
    final siap = ref.watch(siapKirimProvider).value;
    final semuaCabang =
        role != UserRole.branchManager &&
        ref.watch(cabangFilterProvider) == null;
    final kirim = ref.watch(pengirimanProvider).value;
    final stok = role == UserRole.branchManager
        ? ref.watch(stokProvider).value
        : null;
    final batas = DateTime.now().subtract(const Duration(days: 30));
    final gagal = kirim == null
        ? null
        : [
            for (final g in kirim)
              for (final s in g.stops)
                if (s.status == StopStatus.gagal && g.dibuat.isAfter(batas)) s,
          ].length;
    final habis = stok?.where((s) => s.tersedia <= 0).length;
    return BagianBeranda(
      judul: 'Gudang dan pengiriman',
      onTap: () => go('Pengiriman'),
      child: DaftarBeranda([
        BarisAngka(
          label: 'Perlu disiapkan',
          nilai: '${r.perluDisiapkan.length}',
          catatan: r.perluDisiapkan.isEmpty
              ? 'tidak ada antrean'
              : 'tertua: ${umurPesanan(r.perluDisiapkan.first.tanggal)}',
          onTap: () => bukaPerluSiapkan(context),
        ),
        BarisAngka(
          label: semuaCabang
              ? 'Siap angkut, belum dijadwalkan (semua cabang)'
              : 'Siap angkut, belum dijadwalkan',
          nilai: siap == null ? '–' : '${siap.length}',
          onTap: () => go('Pengiriman'),
        ),
        BarisAngka(
          label: 'Dalam perjalanan',
          nilai: kirim == null
              ? '–'
              : '${kirim.where((g) => g.status == PengirimanStatus.berangkat).length}',
          onTap: () => go('Pengiriman'),
        ),
        BarisAngka(
          label: 'Tujuan gagal, 30 hari',
          nilai: gagal == null ? '–' : '$gagal',
          onTap: () => go('Pengiriman'),
        ),
        if (habis != null)
          BarisAngka(
            label: 'Produk stok habis',
            nilai: '$habis',
            catatan: 'tersedia nol atau kurang setelah dikurangi yang dipesan',
            onTap: () => go('Stok'),
          ),
      ]),
    );
  }
}

/// Penetrasi pasar dan kecamatan yang paling perlu digarap (data analisa wilayah).
class _KinerjaCabang extends ConsumerWidget {
  const _KinerjaCabang();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final go = ref.read(navMenuProvider.notifier).go;
    return BagianBeranda(
      judul: 'Kinerja cabang',
      onTap: () => go('Analisa'),
      child: muatBagian<List<WilayahStat>>(
        ref.watch(analisaProvider),
        'analisa',
        () => ref.invalidate(analisaProvider),
        (rows) {
          final aktif = rows.fold<int>(0, (a, r) => a + r.customerAktif);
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
              UtamaBeranda(
                nilai: rupiah(omzet),
                keterangan: 'omzet 6 bulan, semua kecamatan',
              ),
              DaftarBeranda([
                BarisAngka(
                  label: 'Penetrasi',
                  nilai: potensi == 0
                      ? '–'
                      : persenPenetrasi(aktif / potensi * 100),
                  catatan: '$aktif aktif dari potensi $potensi',
                  onTap: () => go('Analisa'),
                ),
                BarisAngka(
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
                DaftarBeranda([
                  for (final r in prioritas)
                    BarisAngka(
                      label: r.kecamatan,
                      warna: warnaPenetrasi(r.status),
                      nilai: 'skor ${r.skorPrioritas?.round()}',
                      catatan:
                          '${r.customerAktif} aktif dari potensi ${r.potensi}',
                      onTap: () => bukaDaftarCustomer(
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
    );
  }
}
