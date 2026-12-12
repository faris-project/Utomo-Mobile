import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/cuti.dart' show LiburNasional;
import '../models/karyawan.dart';
import '../models/models.dart';
import '../providers.dart';
import 'cuti_page.dart' show DialogLibur;
import 'dashboard_manajemen.dart' show DuaKolom;
import 'grafik.dart';
import 'home_shell.dart' show navMenuProvider;
import 'komponen.dart';
import 'profil_page.dart';
import 'surat_peringatan.dart';
import 'theme.dart';

Color _warnaStatus(StatusUbahHr s) => switch (s) {
  StatusUbahHr.disetujui => warnaBaik,
  StatusUbahHr.ditolak => warnaBuruk,
  _ => warnaPerhatian,
};

/// Permintaan yang sekarang giliran user ini: HR untuk tahap pertama, Owner untuk tahap kedua,
/// dan bukan miliknya sendiri.
bool giliranSaya(PermintaanUbahHr r, Profile? me) =>
    me != null &&
    r.diajukanOleh != me.id &&
    ((r.status == StatusUbahHr.menungguHr &&
            me.role == UserRole.hr &&
            !(me.cabangId != null && r.kolom.diProfiles)) ||
        (r.status == StatusUbahHr.menungguOwner && me.role == UserRole.owner));

enum _Saring { semua, belumLengkap, nonaktif }

/// Data karyawan untuk HR dan Owner: daftar, kelengkapan, dan permintaan ubah data.
class KaryawanPage extends ConsumerStatefulWidget {
  const KaryawanPage({super.key});

  @override
  ConsumerState<KaryawanPage> createState() => _KaryawanPageState();
}

class _KaryawanPageState extends ConsumerState<KaryawanPage> {
  bool _permintaan = false;
  _Saring _saring = _Saring.semua;
  String _cari = '';

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(sessionProvider).value;
    final data = ref.watch(karyawanProvider);
    final minta = ref.watch(permintaanUbahHrProvider).value ?? const [];
    final antre = minta.where((r) => giliranSaya(r, me)).length;
    return KolomTengah(
      lebarMaks: 900,
      child: data.when(
        loading: () => const RangkaDaftar(),
        error: (e, _) => StatusError(
          apa: 'data karyawan',
          error: e,
          onCoba: () => ref.invalidate(karyawanProvider),
        ),
        data: (rows) => ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                const ButtonSegment(value: false, label: Text('Karyawan')),
                ButtonSegment(
                  value: true,
                  label: Text(antre > 0 ? 'Permintaan ($antre)' : 'Permintaan'),
                ),
              ],
              selected: {_permintaan},
              onSelectionChanged: (v) => setState(() => _permintaan = v.first),
            ),
            const SizedBox(height: 12),
            if (_permintaan)
              DaftarPermintaanHr(semua: minta)
            else
              ..._daftar(context, rows, me),
          ],
        ),
      ),
    );
  }

  List<Widget> _daftar(BuildContext context, List<Karyawan> rows, Profile? me) {
    final t = Theme.of(context).textTheme;
    final aktif = rows.where((k) => k.aktif).toList();
    final kata = _cari.trim().toLowerCase();
    final tampil = [
      for (final k in rows)
        if (switch (_saring) {
              _Saring.semua => true,
              _Saring.belumLengkap => k.aktif && !k.hrLengkap,
              _Saring.nonaktif => !k.aktif,
            } &&
            (kata.isEmpty ||
                k.nama.toLowerCase().contains(kata) ||
                (k.hr['nomor_id'] ?? '').toLowerCase().contains(kata)))
          k,
    ];
    int n(bool Function(Karyawan) f) => rows.where(f).length;
    return [
      DuaKolom(
        kiri: KartuAngka(
          label: 'Karyawan aktif',
          nilai: '${aktif.length}',
          keterangan: '${rows.length - aktif.length} nonaktif',
        ),
        kanan: KartuAngka(
          label: 'Data HR belum lengkap',
          nilai: '${n((k) => k.aktif && !k.hrLengkap)}',
          keterangan: 'dari ${aktif.length} karyawan aktif',
          onTap: () => setState(() => _saring = _Saring.belumLengkap),
        ),
      ),
      TextField(
        decoration: const InputDecoration(
          hintText: 'Cari nama atau nomor ID',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: (v) => setState(() => _cari = v),
      ),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            for (final (s, label, jumlah) in [
              (_Saring.semua, 'Semua', rows.length),
              (
                _Saring.belumLengkap,
                'Data HR belum lengkap',
                n((k) => k.aktif && !k.hrLengkap),
              ),
              (_Saring.nonaktif, 'Nonaktif', n((k) => !k.aktif)),
            ])
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text('$label $jumlah'),
                  selected: _saring == s,
                  onSelected: (_) => setState(() => _saring = s),
                ),
              ),
          ],
        ),
      ),
      if (tampil.isEmpty)
        const StatusKosong(
          judul: 'Tidak ada karyawan yang cocok',
          pesan: 'Ubah kata pencarian atau pilih kelompok lain.',
        ),
      for (final k in tampil)
        KartuHidup(
          margin: const EdgeInsets.only(bottom: 8),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.of(context).push<void>(
              MaterialPageRoute(builder: (_) => DetailKaryawan(id: k.id)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  FotoKaryawan(k: k, ukuran: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(k.nama, style: t.titleSmall),
                        Text(
                          [
                            k.role.label,
                            if (k.cabangNama != null) k.cabangNama!,
                            if (k.hr['nomor_id'] != null) k.hr['nomor_id']!,
                            if (!k.aktif) 'Nonaktif',
                          ].join(' · '),
                          style: t.bodySmall,
                        ),
                        const SizedBox(height: 4),
                        LinearProgressIndicator(
                          value: k.hrTerisi / k.hrTotal,
                          minHeight: 6,
                          borderRadius: BorderRadius.circular(3),
                          color: k.hrLengkap ? warnaBaik : warnaPerhatian,
                          backgroundColor: const Color(0xFFE6E8EA),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Data HR ${k.hrTerisi} dari ${k.hrTotal} · data diri ${k.diriTerisi} dari ${k.diriTotal}',
                          style: t.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, size: 18, color: warnaNetral),
                ],
              ),
            ),
          ),
        ),
    ];
  }
}

/// Daftar permintaan ubah data HR dengan tombol putus untuk yang sedang giliran user ini.
class DaftarPermintaanHr extends ConsumerStatefulWidget {
  const DaftarPermintaanHr({super.key, required this.semua, this.batas});
  final List<PermintaanUbahHr> semua;

  /// Batasi jumlah baris (dipakai di Beranda); kosong = tampilkan semua.
  final int? batas;

  @override
  ConsumerState<DaftarPermintaanHr> createState() => _DaftarPermintaanHrState();
}

class _DaftarPermintaanHrState extends ConsumerState<DaftarPermintaanHr> {
  bool _semuaStatus = false;

  Future<void> _putus(PermintaanUbahHr r, bool setuju) async {
    String? catatan;
    if (!setuju) {
      catatan = await showDialog<String>(
        context: context,
        builder: (_) => const DialogTeks(
          judul: 'Tolak permintaan',
          label: 'Alasan penolakan',
          aksi: 'Tolak',
        ),
      );
      if (catatan == null || !mounted) return;
    }
    await jalankanHr(
      context,
      ref,
      () => ref
          .read(repositoryProvider)
          .putuskanUbahHr(r.id, setuju, catatan: catatan),
      berhasil: setuju ? 'Permintaan disetujui' : 'Permintaan ditolak',
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final me = ref.watch(sessionProvider).value;
    final cabang = ref.watch(cabangProvider).value ?? const <Cabang>[];
    final status =
        ref.watch(statusKerjaProvider).value ?? const <StatusKerja>[];
    var rows = widget.semua
        .where(
          (r) =>
              widget.batas != null || _semuaStatus ? true : r.status.menunggu,
        )
        .toList();
    if (widget.batas != null) {
      rows = rows.where((r) => giliranSaya(r, me)).take(widget.batas!).toList();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.batas == null)
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Berjalan'),
                selected: !_semuaStatus,
                onSelected: (_) => setState(() => _semuaStatus = false),
              ),
              ChoiceChip(
                label: const Text('Semua'),
                selected: _semuaStatus,
                onSelected: (_) => setState(() => _semuaStatus = true),
              ),
            ],
          ),
        if (rows.isEmpty)
          const StatusKosong(
            judul: 'Tidak ada permintaan',
            pesan:
                'Permintaan ubah data HR dari karyawan atau HR muncul di sini.',
          ),
        for (final r in rows)
          KartuHidup(
            margin: const EdgeInsets.only(top: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${r.karyawanNama}: ${r.kolom.label}',
                          style: t.titleSmall,
                        ),
                      ),
                      LabelStatus(r.status.label, _warnaStatus(r.status)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${(r.lama ?? '').isEmpty ? 'kosong' : tampilHr(r.kolom, r.lama, cabang, status: status)}'
                    '  ->  ${tampilHr(r.kolom, r.baru, cabang, status: status)}',
                    style: t.bodyMedium,
                  ),
                  Text(
                    'Alasan: ${r.alasan} · diajukan ${r.pengajuNama}',
                    style: t.bodySmall,
                  ),
                  if (r.status == StatusUbahHr.ditolak && r.catatan != null)
                    Text('Ditolak: ${r.catatan}', style: t.bodySmall),
                  if (giliranSaya(r, me))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Wrap(
                        spacing: 8,
                        children: [
                          FilledButton(
                            onPressed: () => _putus(r, true),
                            child: const Text('Setujui'),
                          ),
                          OutlinedButton(
                            onPressed: () => _putus(r, false),
                            child: const Text('Tolak'),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Permintaan yang menunggu keputusan user ini (HR atau Owner), untuk Beranda.
class KartuPermintaanHr extends ConsumerWidget {
  const KartuPermintaanHr({super.key, this.buka});

  /// Pindah ke daftar lengkap bila ada lebih dari yang ditampilkan.
  final VoidCallback? buka;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider).value;
    final semua = ref.watch(permintaanUbahHrProvider).value ?? const [];
    final antre = semua.where((r) => giliranSaya(r, me)).toList();
    if (antre.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: KartuGrafik(
        judul: '${antre.length} permintaan ubah data karyawan perlu keputusan',
        onTap: buka,
        child: DaftarPermintaanHr(semua: semua, batas: 3),
      ),
    );
  }
}

/// Tahun yang kalender liburnya masih kosong dan perlu diisi: tahun depan mulai November,
/// kalau tidak tahun ini. Null bila sudah terisi.
int? tahunLiburKosong(List<LiburNasional> libur, DateTime sekarang) {
  final tahun = sekarang.month >= 11 ? sekarang.year + 1 : sekarang.year;
  return libur.any((l) => l.tanggal.year == tahun) ? null : tahun;
}

/// Pengingat untuk HR pusat dan Owner: libur nasional diisi manual tiap tahun.
class KartuKalenderLibur extends ConsumerWidget {
  const KartuKalenderLibur({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider).value;
    if (me == null ||
        !(me.role == UserRole.owner ||
            (me.role == UserRole.hr && me.cabangId == null))) {
      return const SizedBox.shrink();
    }
    final libur = ref.watch(liburNasionalProvider).value;
    final tahun = libur == null
        ? null
        : tahunLiburKosong(libur, DateTime.now());
    if (tahun == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: KartuGrafik(
        judul: 'Kalender libur $tahun masih kosong',
        onTap: () => showDialog<void>(
          context: context,
          builder: (_) => const DialogLibur(),
        ),
        child: Text(
          'Tanpa libur nasional, tanggal merah dihitung hari kerja dan bisa muncul sebagai alpa. Ketuk untuk mengisi.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      ),
    );
  }
}

/// Satu karyawan: semua data HR, data diri, dan aksi HR.
class DetailKaryawan extends ConsumerWidget {
  const DetailKaryawan({super.key, required this.id});
  final String id;

  Future<void> _aksiKolom(
    BuildContext context,
    WidgetRef ref,
    Karyawan k,
    KolomHr kol,
    List<Cabang> cabang,
  ) async {
    final ada = (k.nilaiHr(kol) ?? '').isNotEmpty;
    final ajukan = ada || kol.diProfiles;
    final status = await ref.read(statusKerjaProvider.future);
    if (!context.mounted) return;
    final hasil = await dialogNilaiHr(
      context,
      kol,
      ajukan: ajukan,
      sekarang: k.nilaiHr(kol),
      cabang: cabang,
      status: status,
    );
    if (hasil == null || !context.mounted) return;
    final repo = ref.read(repositoryProvider);
    await jalankanHr(
      context,
      ref,
      () => ajukan
          ? repo.ajukanUbahHr(k.id, kol, hasil.nilai, hasil.alasan)
          : repo.isiDataHr(k.id, {kol.kode: hasil.nilai}),
      berhasil: ajukan ? 'Permintaan dikirim, menunggu Owner' : 'Data disimpan',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final me = ref.watch(sessionProvider).value;
    final k = ref
        .watch(karyawanProvider)
        .value
        ?.where((x) => x.id == id)
        .firstOrNull;
    final cabang = ref.watch(cabangProvider).value ?? const <Cabang>[];
    final status =
        ref.watch(statusKerjaProvider).value ?? const <StatusKerja>[];
    final minta = ref.watch(permintaanUbahHrProvider).value ?? const [];
    final jadiHr = me?.role == UserRole.hr;
    final bisaIsi = me != null && me.role.bisaLihatKaryawan;
    return Scaffold(
      appBar: AppBar(title: Text(k?.nama ?? 'Karyawan')),
      body: k == null
          ? const RangkaDaftar()
          : KolomTengah(
              lebarMaks: 800,
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      FotoKaryawan(k: k, ukuran: 64),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(k.nama, style: t.titleLarge),
                            Text(
                              [
                                k.role.label,
                                if (k.cabangNama != null) k.cabangNama!,
                              ].join(' · '),
                              style: t.bodyMedium,
                            ),
                            if (!k.aktif)
                              const LabelStatus('Akun nonaktif', warnaBuruk),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  KartuHidup(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Data kepegawaian', style: t.titleSmall),
                          Text(
                            'Data kosong diisi langsung oleh HR. Mengubah data yang sudah ada butuh persetujuan HR lalu Owner.',
                            style: t.bodySmall,
                          ),
                          for (final kel in KolomHr.kelompokUrut) ...[
                            const SizedBox(height: 12),
                            Text(kel, style: t.labelLarge),
                            for (final kol in KolomHr.values.where(
                              (x) => x.kelompok == kel,
                            ))
                              BarisDataHr(
                                kolom: kol,
                                nilai: tampilHr(
                                  kol,
                                  k.nilaiHr(kol),
                                  cabang,
                                  status: status,
                                ),
                                menunggu: minta
                                    .where(
                                      (r) =>
                                          r.profileId == k.id &&
                                          r.kolom == kol &&
                                          r.status.menunggu,
                                    )
                                    .firstOrNull,
                                aksi:
                                    (k.nilaiHr(kol) ?? '').isEmpty &&
                                        !kol.diProfiles
                                    ? (bisaIsi ? 'Isi' : null)
                                    : (jadiHr &&
                                              !(me?.cabangId != null &&
                                                  kol.diProfiles &&
                                                  k.id != me?.id)
                                          ? 'Ajukan perubahan'
                                          : null),
                                onAksi: () =>
                                    _aksiKolom(context, ref, k, kol, cabang),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  KartuHidup(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Data diri', style: t.titleSmall),
                          Text(
                            'Diisi karyawan sendiri. HR hanya membaca.',
                            style: t.bodySmall,
                          ),
                          const SizedBox(height: 8),
                          for (final d in KolomDiri.values)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(d.label, style: t.bodySmall),
                                  Text(
                                    k.diri[d.kode] ?? 'Belum diisi',
                                    style: k.diri[d.kode] == null
                                        ? t.bodyMedium?.copyWith(
                                            color: warnaNetral,
                                          )
                                        : t.bodyMedium,
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  KartuSuratPeringatan(
                    profileId: k.id,
                    nama: k.nama,
                    bisaKelola: bisaIsi && k.id != me.id,
                  ),
                  if (jadiHr && k.id != me?.id && k.role != UserRole.owner) ...[
                    const SizedBox(height: 16),
                    OutlinedButton(
                      onPressed: () => jalankanHr(
                        context,
                        ref,
                        () => ref
                            .read(repositoryProvider)
                            .aturAkunAktif(k.id, !k.aktif),
                        berhasil: k.aktif
                            ? 'Akun dinonaktifkan'
                            : 'Akun diaktifkan kembali',
                      ),
                      child: Text(
                        k.aktif ? 'Nonaktifkan akun' : 'Aktifkan akun kembali',
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}

/// Beranda HR: antrean permintaan dan kelengkapan data karyawan.
class BerandaHr extends ConsumerWidget {
  const BerandaHr({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final go = ref.read(navMenuProvider.notifier).go;
    final karyawan = ref.watch(karyawanProvider);
    final minta = ref.watch(permintaanUbahHrProvider).value ?? const [];
    final me = ref.watch(sessionProvider).value;
    final antre = minta.where((r) => giliranSaya(r, me)).length;
    return KolomTengah(
      lebarMaks: 900,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (me?.role == UserRole.hr)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                me?.cabangId == null
                    ? 'HR pusat: semua cabang'
                    : 'HR cabang ${(ref.watch(cabangProvider).value ?? const <Cabang>[]).where((c) => c.id == me?.cabangId).firstOrNull?.nama ?? ''}: hanya karyawan cabang ini',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          const KartuKalenderLibur(),
          KartuPermintaanHr(buka: () => go('Karyawan')),
          karyawan.when(
            loading: () => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (e, _) => StatusError(
              apa: 'data karyawan',
              error: e,
              onCoba: () => ref.invalidate(karyawanProvider),
            ),
            data: (rows) {
              final aktif = rows.where((k) => k.aktif).toList();
              final kurang = aktif.where((k) => !k.hrLengkap).length;
              final diriKurang = aktif
                  .where((k) => k.diriTerisi < k.diriTotal)
                  .length;
              return Column(
                children: [
                  DuaKolom(
                    kiri: KartuAngka(
                      label: 'Karyawan aktif',
                      nilai: '${aktif.length}',
                      keterangan: '${rows.length - aktif.length} nonaktif',
                      onTap: () => go('Karyawan'),
                    ),
                    kanan: KartuAngka(
                      label: 'Permintaan menunggu keputusan saya',
                      nilai: '$antre',
                      keterangan: antre == 0
                          ? 'tidak ada antrean'
                          : 'lihat di Karyawan, tab Permintaan',
                      onTap: () => go('Karyawan'),
                    ),
                  ),
                  KartuGrafik(
                    judul: 'Kelengkapan data',
                    keterangan: 'Karyawan aktif',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        BatangProporsi(
                          nilai: (aktif.length - kurang).toDouble(),
                          maks: aktif.isEmpty ? 1 : aktif.length.toDouble(),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '${aktif.length - kurang} dari ${aktif.length} punya data HR lengkap.',
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                        Text(
                          '${aktif.length - diriKurang} dari ${aktif.length} sudah melengkapi data dirinya.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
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
