import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../models/karyawan.dart';
import '../models/models.dart';
import '../providers.dart';
import 'keamanan_akun.dart';
import 'komponen.dart';
import 'surat_peringatan.dart';
import 'theme.dart';

/// Pemilih foto profil dari galeri. Diganti di uji widget.
Future<Uint8List?> Function() ambilFotoProfil = () async {
  final f = await ImagePicker().pickImage(
    source: ImageSource.gallery,
    maxWidth: 800,
    imageQuality: 80,
  );
  return f?.readAsBytes();
};

String _pesan(Object e) =>
    e.toString().replaceFirst('Exception: ', '').replaceFirst('Gagal: ', '');

void _segarkan(WidgetRef ref) {
  ref
    ..invalidate(profilSayaProvider)
    ..invalidate(karyawanProvider)
    ..invalidate(permintaanUbahHrProvider);
}

String tanggalIndo(String? iso) {
  final d = iso == null ? null : DateTime.tryParse(iso);
  return d == null ? (iso ?? '') : DateFormat('d MMM yyyy', 'id_ID').format(d);
}

/// Jalankan aksi dan tampilkan pesan bila gagal. Mengembalikan true bila berhasil.
Future<bool> jalankanHr(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() kerja, {
  String? berhasil,
}) async {
  try {
    await kerja();
    _segarkan(ref);
    if (berhasil != null && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(berhasil)));
    }
    return true;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Gagal: ${_pesan(e)}')));
    }
    return false;
  }
}

/// Teks tampilan satu data HR (tanggal dan pilihan diterjemahkan).
String tampilHr(
  KolomHr k,
  String? nilai,
  List<Cabang> cabang, {
  List<StatusKerja> status = const [],
}) {
  if (nilai == null || nilai.isEmpty) return '';
  if (k.tipe == TipeIsi.tanggal) return tanggalIndo(nilai);
  if (k == KolomHr.statusKerja) {
    return status.where((s) => s.kode == nilai).firstOrNull?.nama ?? nilai;
  }
  return k.tampil(
    nilai,
    namaCabang: (id) => cabang.where((c) => c.id == id).firstOrNull?.nama ?? id,
  );
}

/// Isian satu data HR: pengisian awal (HR) atau pengajuan perubahan (dengan alasan).
Future<({String nilai, String alasan})?> dialogNilaiHr(
  BuildContext context,
  KolomHr kolom, {
  required bool ajukan,
  String? sekarang,
  List<Cabang> cabang = const [],
  List<StatusKerja> status = const [],
}) => showDialog<({String nilai, String alasan})>(
  context: context,
  builder: (_) => _DialogNilaiHr(
    kolom: kolom,
    ajukan: ajukan,
    sekarang: sekarang,
    cabang: cabang,
    status: status,
  ),
);

class _DialogNilaiHr extends StatefulWidget {
  const _DialogNilaiHr({
    required this.kolom,
    required this.ajukan,
    required this.cabang,
    required this.status,
    this.sekarang,
  });
  final KolomHr kolom;
  final bool ajukan;
  final String? sekarang;
  final List<Cabang> cabang;
  final List<StatusKerja> status;

  @override
  State<_DialogNilaiHr> createState() => _DialogNilaiHrState();
}

class _DialogNilaiHrState extends State<_DialogNilaiHr> {
  final _teks = TextEditingController();
  final _alasan = TextEditingController();
  String? _nilai;
  String? _galat;

  @override
  void dispose() {
    _teks.dispose();
    _alasan.dispose();
    super.dispose();
  }

  Future<void> _pilihTanggal() async {
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(widget.sekarang ?? '') ?? DateTime(2000),
      firstDate: DateTime(1940),
      lastDate: DateTime(2100),
    );
    if (d != null) {
      setState(() {
        _nilai = DateFormat('yyyy-MM-dd').format(d);
        _teks.text = tanggalIndo(_nilai);
      });
    }
  }

  void _simpan() {
    final k = widget.kolom;
    final v = (k.tipe == TipeIsi.teks ? _teks.text : _nilai ?? '').trim();
    if (v.isEmpty) {
      setState(() => _galat = 'Isi ${k.label.toLowerCase()}');
      return;
    }
    if (widget.ajukan && _alasan.text.trim().isEmpty) {
      setState(() => _galat = 'Isi alasan perubahan');
      return;
    }
    Navigator.pop(context, (nilai: v, alasan: _alasan.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.kolom;
    final opsi = k.tipe == TipeIsi.cabang
        ? [for (final c in widget.cabang) (c.id, c.nama)]
        : k == KolomHr.statusKerja
        ? [
            for (final s in widget.status)
              if (s.aktif) (s.kode, s.nama),
          ]
        : k.opsi;
    return AlertDialog(
      title: Text(
        widget.ajukan ? 'Ajukan perubahan ${k.label}' : 'Isi ${k.label}',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.ajukan)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'Perubahan disetujui HR, lalu Owner. Nilai baru berlaku setelah keduanya setuju.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
            switch (k.tipe) {
              TipeIsi.teks => TextField(
                controller: _teks,
                decoration: InputDecoration(labelText: k.label),
              ),
              TipeIsi.tanggal => TextField(
                controller: _teks,
                readOnly: true,
                onTap: _pilihTanggal,
                decoration: InputDecoration(
                  labelText: k.label,
                  suffixIcon: const Icon(Icons.calendar_today_outlined),
                ),
              ),
              _ => DropdownButtonFormField<String>(
                initialValue: _nilai,
                decoration: InputDecoration(labelText: k.label),
                items: [
                  for (final o in opsi)
                    DropdownMenuItem(value: o.$1, child: Text(o.$2)),
                ],
                onChanged: (v) => setState(() => _nilai = v),
              ),
            },
            if (widget.ajukan) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _alasan,
                decoration: const InputDecoration(
                  labelText: 'Alasan perubahan',
                ),
              ),
            ],
            if (_galat != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _galat!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _simpan,
          child: Text(widget.ajukan ? 'Ajukan' : 'Simpan'),
        ),
      ],
    );
  }
}

/// Baris satu data HR: nilai, kunci, status permintaan yang berjalan, dan tombol aksi.
class BarisDataHr extends StatelessWidget {
  const BarisDataHr({
    super.key,
    required this.kolom,
    required this.nilai,
    this.menunggu,
    this.aksi,
    this.onAksi,
  });
  final KolomHr kolom;
  final String nilai;
  final PermintaanUbahHr? menunggu;
  final String? aksi;
  final VoidCallback? onAksi;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(kolom.label, style: t.bodySmall),
                Text(
                  nilai.isEmpty ? 'Belum diisi' : nilai,
                  style: nilai.isEmpty
                      ? t.bodyMedium?.copyWith(color: warnaNetral)
                      : t.bodyMedium,
                ),
                if (menunggu != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: LabelStatus(
                      '${menunggu!.status.label}: ${menunggu!.baru}',
                      warnaPerhatian,
                    ),
                  ),
              ],
            ),
          ),
          if (aksi != null && menunggu == null)
            TextButton(onPressed: onAksi, child: Text(aksi!)),
        ],
      ),
    );
  }
}

/// Profil user yang sedang masuk: data kepegawaian (dikunci HR) dan data diri (bisa dilengkapi).
class ProfilSayaPage extends ConsumerWidget {
  const ProfilSayaPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(profilSayaProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Profil saya')),
      body: data.when(
        loading: () => const RangkaDaftar(),
        error: (e, _) => StatusError(
          apa: 'profil',
          error: e,
          onCoba: () => ref.invalidate(profilSayaProvider),
        ),
        data: (k) => KolomTengah(child: _IsiProfil(k: k)),
      ),
    );
  }
}

class _IsiProfil extends ConsumerStatefulWidget {
  const _IsiProfil({required this.k});
  final Karyawan k;

  @override
  ConsumerState<_IsiProfil> createState() => _IsiProfilState();
}

class _IsiProfilState extends ConsumerState<_IsiProfil> {
  late final Map<String, TextEditingController> _c = {
    for (final d in KolomDiri.values)
      d.kode: TextEditingController(text: widget.k.diri[d.kode] ?? ''),
  };
  bool _simpan = false;

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _gantiFoto() async {
    final repo = ref.read(repositoryProvider);
    final foto = await ambilFotoProfil();
    if (foto == null || !mounted) return;
    await jalankanHr(context, ref, () async {
      final path = await repo.unggahFotoProfil(foto);
      await repo.simpanProfilSaya({'foto_path': path});
    }, berhasil: 'Foto profil diperbarui');
  }

  Future<void> _simpanDiri() async {
    setState(() => _simpan = true);
    await jalankanHr(
      context,
      ref,
      () => ref.read(repositoryProvider).simpanProfilSaya({
        for (final e in _c.entries) e.key: e.value.text,
      }),
      berhasil: 'Data diri disimpan',
    );
    if (mounted) setState(() => _simpan = false);
  }

  Future<void> _ajukan(KolomHr kolom, List<Cabang> cabang) async {
    final k = widget.k;
    final status = await ref.read(statusKerjaProvider.future);
    if (!mounted) return;
    final hasil = await dialogNilaiHr(
      context,
      kolom,
      ajukan: true,
      sekarang: k.nilaiHr(kolom),
      cabang: cabang,
      status: status,
    );
    if (hasil == null || !mounted) return;
    await jalankanHr(
      context,
      ref,
      () => ref
          .read(repositoryProvider)
          .ajukanUbahHr(k.id, kolom, hasil.nilai, hasil.alasan),
      berhasil: 'Permintaan dikirim ke HR',
    );
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.k;
    final t = Theme.of(context).textTheme;
    final cabang = ref.watch(cabangProvider).value ?? const <Cabang>[];
    final status =
        ref.watch(statusKerjaProvider).value ?? const <StatusKerja>[];
    final semua = ref.watch(permintaanUbahHrProvider).value ?? const [];
    final milikku = [
      for (final r in semua)
        if (r.profileId == k.id) r,
    ];
    PermintaanUbahHr? menunggu(KolomHr kol) =>
        milikku.where((r) => r.kolom == kol && r.status.menunggu).firstOrNull;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _KepalaProfil(k: k, onGantiFoto: _gantiFoto),
        const SizedBox(height: 16),
        KartuSuratPeringatan(
          profileId: k.id,
          nama: k.nama,
          bisaKelola: false,
          sembunyiKosong: true,
        ),
        KartuHidup(
          child: ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Ganti sandi'),
            subtitle: const Text(
              'Minimal 12 karakter. Sandi lama diminta lagi.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showDialog<void>(
              context: context,
              builder: (_) => const DialogGantiSandi(),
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
                Row(
                  children: [
                    const Icon(Icons.lock_outline, size: 18),
                    const SizedBox(width: 8),
                    Text('Data kepegawaian', style: t.titleSmall),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'Dikelola HR. Mengubahnya butuh persetujuan HR dan Owner.',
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
                      menunggu: menunggu(kol),
                      aksi: (k.nilaiHr(kol) ?? '').isEmpty
                          ? 'Ajukan isi'
                          : 'Ajukan perubahan',
                      onAksi: () => _ajukan(kol, cabang),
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
                const SizedBox(height: 4),
                Text(
                  '${k.diriTerisi} dari ${k.diriTotal} terisi. Bisa dilengkapi dan diubah kapan saja.',
                  style: t.bodySmall,
                ),
                const SizedBox(height: 12),
                for (final d in KolomDiri.values)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: TextField(
                      controller: _c[d.kode],
                      maxLines: d == KolomDiri.alamat ? 3 : 1,
                      keyboardType: switch (d) {
                        KolomDiri.noHp ||
                        KolomDiri.whatsapp ||
                        KolomDiri.daruratNo => TextInputType.phone,
                        KolomDiri.emailPribadi => TextInputType.emailAddress,
                        _ => TextInputType.text,
                      },
                      decoration: InputDecoration(labelText: d.label),
                    ),
                  ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _simpan ? null : _simpanDiri,
                    child: const Text('Simpan data diri'),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (milikku.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Permintaan perubahan saya', style: t.titleSmall),
          for (final r in milikku)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${r.kolom.label}: ${r.baru}'),
              subtitle: Text(
                r.status == StatusUbahHr.ditolak && r.catatan != null
                    ? 'Ditolak: ${r.catatan}'
                    : r.alasan,
                style: t.bodySmall,
              ),
              trailing: LabelStatus(r.status.label, _warnaStatus(r.status)),
            ),
        ],
      ],
    );
  }
}

Color _warnaStatus(StatusUbahHr s) => switch (s) {
  StatusUbahHr.disetujui => warnaBaik,
  StatusUbahHr.ditolak => warnaBuruk,
  _ => warnaPerhatian,
};

/// Foto, nama, dan jabatan di kepala profil. Foto diambil lewat alamat sementara.
class FotoKaryawan extends ConsumerWidget {
  const FotoKaryawan({super.key, required this.k, this.ukuran = 64});
  final Karyawan k;
  final double ukuran;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inisial = k.nama.isEmpty
        ? '?'
        : k.nama.characters.first.toUpperCase();
    final fallback = CircleAvatar(radius: ukuran / 2, child: Text(inisial));
    final path = k.fotoPath;
    if (path == null) return fallback;
    return FutureBuilder<String?>(
      future: ref.read(repositoryProvider).urlFotoProfil(path),
      builder: (_, s) => s.data == null
          ? fallback
          : CircleAvatar(
              radius: ukuran / 2,
              backgroundImage: NetworkImage(s.data!),
              onBackgroundImageError: (_, _) {},
              child: const SizedBox.shrink(),
            ),
    );
  }
}

class _KepalaProfil extends StatelessWidget {
  const _KepalaProfil({required this.k, required this.onGantiFoto});
  final Karyawan k;
  final VoidCallback onGantiFoto;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      children: [
        FotoKaryawan(k: k, ukuran: 72),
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
              TextButton.icon(
                onPressed: onGantiFoto,
                icon: const Icon(Icons.photo_camera_outlined, size: 18),
                label: const Text('Ganti foto'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
