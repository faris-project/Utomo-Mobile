import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../data/lokasi_aman.dart';
import '../models/models.dart';
import '../providers.dart';
import 'bukti_terima.dart';
import 'komponen.dart';
import 'theme.dart';

/// Pengambil foto bukti. Diganti di uji widget karena kamera tidak ada di sana.
Future<Uint8List?> Function() ambilFotoBukti = () async {
  final f = await ImagePicker().pickImage(
    source: ImageSource.camera,
    maxWidth: 1600,
    imageQuality: 80,
  );
  return f?.readAsBytes();
};

void _segarkan(WidgetRef ref) {
  ref
    ..invalidate(pengirimanProvider)
    ..invalidate(permintaanPulangProvider)
    ..invalidate(percobaanProvider)
    ..invalidate(buktiTerimaProvider)
    ..invalidate(returProvider)
    ..invalidate(pesananProvider)
    ..invalidate(stokProvider);
}

Future<void> _jalankan(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() kerja,
) async {
  try {
    await kerja();
    _segarkan(ref);
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Gagal: ${e.toString().replaceFirst('Exception: ', '')}'),
      ),
    );
  }
}

String _jam(DateTime t) => DateFormat.Hm().format(t);

/// Daftar percobaan yang sudah dicatat untuk satu tujuan. Kosong bila belum ada.
class RiwayatPercobaan extends ConsumerWidget {
  const RiwayatPercobaan({super.key, required this.stopId});
  final String stopId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final list = ref.watch(percobaanProvider(stopId)).value ?? const [];
    if (list.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final p in list)
            Text(
              'Percobaan ${p.nomor}: ${p.alasan.label}, ${_jam(p.waktu)}'
              '${p.jarakM == null ? '' : ', ${p.jarakM!.round()} m dari customer'}'
              '${p.alasan.dihitung ? '' : ' (tidak dihitung)'}',
              style: t.bodySmall,
            ),
        ],
      ),
    );
  }
}

/// Tombol kurir untuk satu tujuan yang masih menunggu: navigasi, terkirim, catat gagal,
/// dan ajukan pulang. Status percobaan dan pengajuan tampil di atasnya.
class AksiTujuanKurir extends ConsumerWidget {
  const AksiTujuanKurir({
    super.key,
    required this.stop,
    required this.onNavigasi,
  });
  final PengirimanStop stop;
  final VoidCallback onNavigasi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final percobaan = ref.watch(percobaanProvider(stop.id)).value ?? const [];
    final pulang = [
      for (final p
          in ref.watch(permintaanPulangProvider).value ??
              const <PermintaanPulang>[])
        if (p.stopId == stop.id) p,
    ];
    final menunggu = pulang.where((p) => p.menunggu).firstOrNull;
    final ditolak = pulang.where((p) => p.status == 'ditolak').length;
    final izin = batasPercobaan + ditolak;
    final hitung = percobaan.where((p) => p.alasan.dihitung).length;
    final adaKendala = percobaan.any((p) => !p.alasan.dihitung);
    final bolehPulang = hitung >= izin || adaKendala;
    final bolehCatat = hitung < izin;
    final repo = ref.read(repositoryProvider);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (percobaan.isNotEmpty || menunggu != null)
            Text(
              menunggu != null
                  ? 'Menunggu keputusan sales. Batas jawab pukul ${_jam(menunggu.batasAt)}.'
                  : 'Percobaan gagal $hitung dari $izin.',
              style: t.bodyMedium,
            ),
          if (ditolak > 0 && menunggu == null)
            Text(
              'Sales menolak pengajuan pulang $ditolak kali, percobaan ditambah.',
              style: t.bodySmall,
            ),
          RiwayatPercobaan(stopId: stop.id),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: onNavigasi,
                child: const Text('Navigasi'),
              ),
              FilledButton(
                onPressed: menunggu != null
                    ? null
                    : () async {
                        final ok = await bukaLembarBuktiTerima(context, stop);
                        if (ok) _segarkan(ref);
                      },
                child: const Text('Terkirim'),
              ),
              if (menunggu == null && bolehCatat)
                OutlinedButton(
                  onPressed: () => _catat(context, ref, stop),
                  child: const Text('Gagal kirim'),
                ),
              if (menunggu == null && bolehPulang)
                FilledButton.tonal(
                  onPressed: () =>
                      _jalankan(context, ref, () => repo.ajukanPulang(stop.id)),
                  child: const Text('Ajukan pulang'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _catat(
    BuildContext context,
    WidgetRef ref,
    PengirimanStop s,
  ) async {
    final hasil = await showModalBottomSheet<_HasilPercobaan>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LembarPercobaan(customer: s.customerNama),
    );
    if (hasil == null || !context.mounted) return;
    await _jalankan(context, ref, () async {
      final lokasi = await ambilLokasi();
      await ref
          .read(repositoryProvider)
          .catatPercobaan(
            s.id,
            hasil.alasan.kode,
            hasil.foto,
            lat: lokasi.posisi.latitude,
            lng: lokasi.posisi.longitude,
          );
    });
  }
}

class _HasilPercobaan {
  const _HasilPercobaan(this.alasan, this.foto);
  final AlasanGagal alasan;
  final Uint8List foto;
}

class _LembarPercobaan extends ConsumerStatefulWidget {
  const _LembarPercobaan({required this.customer});
  final String customer;

  @override
  ConsumerState<_LembarPercobaan> createState() => _LembarPercobaanState();
}

class _LembarPercobaanState extends ConsumerState<_LembarPercobaan> {
  AlasanGagal? _alasan;
  Uint8List? _foto;
  String? _galat;

  Future<void> _ambil() async {
    try {
      final f = await ambilFotoBukti();
      if (f != null && mounted) setState(() => _foto = f);
    } catch (e) {
      if (mounted) {
        setState(() => _galat = e.toString().replaceFirst('Exception: ', ''));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Gagal kirim ke ${widget.customer}', style: t.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Pilih alasan, foto lokasi dari kamera. Titik GPS dan waktu dicatat otomatis.',
              style: t.bodySmall,
            ),
            const SizedBox(height: 8),
            RadioGroup<AlasanGagal>(
              groupValue: _alasan,
              onChanged: (v) => setState(() => _alasan = v),
              child: Column(
                children: [
                  for (final a
                      in (ref.watch(alasanGagalProvider).value ??
                              const <AlasanGagal>[])
                          .where((a) => a.aktif))
                    RadioListTile<AlasanGagal>(
                      value: a,
                      title: Text(a.label),
                      subtitle: a.dihitung
                          ? null
                          : const Text('Tidak dihitung sebagai percobaan'),
                      contentPadding: EdgeInsets.zero,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _ambil,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text(_foto == null ? 'Ambil foto' : 'Foto ulang'),
                ),
                if (_foto != null) ...[
                  const SizedBox(width: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.memory(
                      _foto!,
                      width: 56,
                      height: 56,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) =>
                          const Icon(Icons.image_outlined, size: 56),
                    ),
                  ),
                ],
              ],
            ),
            if (_galat != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(_galat!, style: t.bodySmall),
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _alasan == null || _foto == null
                    ? null
                    : () => Navigator.pop(
                        context,
                        _HasilPercobaan(_alasan!, _foto!),
                      ),
                child: const Text('Simpan percobaan'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pengajuan pulang yang menunggu keputusan user ini (sales pemilik pesanan atau Owner).
class KartuPermintaanPulang extends ConsumerWidget {
  const KartuPermintaanPulang({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cabang = ref.watch(cabangFilterProvider);
    final daftar = [
      for (final p
          in ref.watch(permintaanPulangProvider).value ??
              const <PermintaanPulang>[])
        if (p.menunggu && (cabang == null || p.cabangId == cabang)) p,
    ];
    if (daftar.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    return KartuHidup(
      margin: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Text(
              '${daftar.length} pengajuan pulang perlu keputusan',
              style: t.titleSmall,
            ),
          ),
          for (final p in daftar)
            ListTile(
              title: Text(p.customerNama),
              subtitle: Text(
                '${p.kurirNama} mengajukan pulang. Batas jawab pukul ${_jam(p.batasAt)}.',
                style: t.bodySmall,
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _putuskan(context, ref, p),
            ),
        ],
      ),
    );
  }

  Future<void> _putuskan(
    BuildContext context,
    WidgetRef ref,
    PermintaanPulang p,
  ) async {
    final repo = ref.read(repositoryProvider);
    final percobaan = await repo.percobaan(p.stopId);
    final ditolak =
        (ref.read(permintaanPulangProvider).value ?? const <PermintaanPulang>[])
            .where((x) => x.stopId == p.stopId && x.status == 'ditolak')
            .length;
    final fotoUrl = <String, String?>{
      for (final x in percobaan) x.id: await repo.urlBukti(x.fotoPath),
    };
    if (!context.mounted) return;
    final k = await showModalBottomSheet<KeputusanPulang>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _LembarKeputusan(
        p: p,
        percobaan: percobaan,
        fotoUrl: fotoUrl,
        sisaTolak: maksTolakPulang - ditolak,
      ),
    );
    if (k == null || !context.mounted) return;
    String? catatan;
    if (k == KeputusanPulang.tolak) {
      catatan = await showDialog<String>(
        context: context,
        builder: (_) => const DialogTeks(
          judul: 'Tolak pengajuan pulang',
          label: 'Alasan, untuk kurir',
          aksi: 'Tolak',
        ),
      );
      if (catatan == null || !context.mounted) return;
    }
    await _jalankan(
      context,
      ref,
      () => repo.putuskanPulang(p.id, k, catatan: catatan),
    );
  }
}

class _LembarKeputusan extends StatelessWidget {
  const _LembarKeputusan({
    required this.p,
    required this.percobaan,
    required this.fotoUrl,
    required this.sisaTolak,
  });
  final PermintaanPulang p;
  final List<PercobaanKirim> percobaan;
  final Map<String, String?> fotoUrl;
  final int sisaTolak;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          children: [
            Text(p.customerNama, style: t.titleLarge),
            Text(
              '${p.kurirNama} sudah mencoba ${percobaan.length} kali dan minta pulang. '
              'Batas jawab pukul ${_jam(p.batasAt)}.',
              style: t.bodyMedium,
            ),
            const SizedBox(height: 12),
            Text('Bukti percobaan', style: t.titleSmall),
            for (final x in percobaan)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: _Foto(url: fotoUrl[x.id]),
                title: Text('Percobaan ${x.nomor}: ${x.alasan.label}'),
                subtitle: Text(
                  '${_jam(x.waktu)}${x.jarakM == null ? ', customer belum punya titik lokasi' : ', ${x.jarakM!.round()} m dari customer'}',
                  style: t.bodySmall,
                ),
              ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context, KeputusanPulang.tunda),
                child: const Text('Tunda dan jadwalkan ulang'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: () =>
                    Navigator.pop(context, KeputusanPulang.batalkan),
                child: const Text('Batalkan pesanan'),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: sisaTolak > 0
                    ? () => Navigator.pop(context, KeputusanPulang.tolak)
                    : null,
                child: Text(
                  sisaTolak > 0
                      ? 'Tolak, kurir coba sekali lagi (sisa $sisaTolak)'
                      : 'Batas penolakan sudah habis',
                  style: TextStyle(color: sisaTolak > 0 ? warnaNetral : null),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Foto extends StatelessWidget {
  const _Foto({required this.url});
  final String? url;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(6),
    child: SizedBox(
      width: 56,
      height: 56,
      child: url == null
          ? const ColoredBox(
              color: Color(0xFFF1F3F4),
              child: Icon(Icons.image_not_supported_outlined),
            )
          : Image.network(
              url!,
              fit: BoxFit.cover,
              cacheWidth: (56 * MediaQuery.devicePixelRatioOf(context)).round(),
              errorBuilder: (_, _, _) => const ColoredBox(
                color: Color(0xFFF1F3F4),
                child: Icon(Icons.broken_image_outlined),
              ),
            ),
    ),
  );
}

/// BM mengatur berapa jam sales punya waktu menjawab pengajuan pulang; lewat dari itu
/// pesanan dibatalkan otomatis oleh server.
Future<void> aturBatasPulangDialog(
  BuildContext context,
  WidgetRef ref,
  String cabangId,
) async {
  final repo = ref.read(repositoryProvider);
  try {
    final awal = await repo.batasPulangJam(cabangId);
    if (!context.mounted) return;
    final jam = await showDialog<int>(
      context: context,
      builder: (_) => _DialogBatasPulang(awal: awal),
    );
    if (jam == null || jam == awal || !context.mounted) return;
    await repo.aturBatasPulang(cabangId, jam);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('Batas jawab pengajuan pulang: $jam jam')),
    );
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Gagal: ${e.toString().replaceFirst('Exception: ', '')}'),
      ),
    );
  }
}

class _DialogBatasPulang extends StatefulWidget {
  const _DialogBatasPulang({required this.awal});
  final int awal;

  @override
  State<_DialogBatasPulang> createState() => _DialogBatasPulangState();
}

class _DialogBatasPulangState extends State<_DialogBatasPulang> {
  late int _jam = widget.awal;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Batas jawab pengajuan pulang'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Sales punya waktu ini untuk menjawab sejak kurir mengajukan pulang. '
          'Lewat dari itu, pesanan dibatalkan otomatis. Berlaku untuk pengajuan berikutnya.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        Text('$_jam jam', style: Theme.of(context).textTheme.titleLarge),
        Slider(
          value: _jam.toDouble(),
          min: 1,
          max: 12,
          divisions: 11,
          label: '$_jam jam',
          semanticFormatterCallback: (v) => '${v.round()} jam',
          onChanged: (v) => setState(() => _jam = v.round()),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _jam),
        child: const Text('Simpan'),
      ),
    ],
  );
}
