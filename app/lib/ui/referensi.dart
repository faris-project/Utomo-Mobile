import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';

/// Daftar alasan gagal kirim; hanya Owner yang mengubah (dijaga juga di database).
class DialogAlasanGagal extends ConsumerWidget {
  const DialogAlasanGagal({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(alasanGagalProvider);
    return _DaftarReferensi(
      judul: 'Alasan gagal kirim',
      catatan:
          'Alasan yang tidak dihitung tidak memakai jatah percobaan kurir. '
          'Perubahan berlaku untuk catatan berikutnya; riwayat tetap.',
      muat: data.when(
        data: (rows) => [
          for (final a in rows)
            _Baris(
              a.kode,
              a.nama,
              a.aktif,
              a.dihitung ? 'Dihitung sebagai percobaan' : 'Tidak dihitung',
              dihitung: a.dihitung,
            ),
        ],
        loading: () => null,
        error: (e, _) => const [],
      ),
      galat: data.hasError ? 'Gagal memuat: ${data.error}' : null,
      pakaiDihitung: true,
      simpan: (b) async {
        await ref
            .read(repositoryProvider)
            .aturAlasanGagal(b.kode, b.nama, b.dihitung ?? true, b.aktif);
        ref.invalidate(alasanGagalProvider);
      },
    );
  }
}

/// Daftar status kerja karyawan; Owner dan HR pusat yang mengubah.
class DialogStatusKerja extends ConsumerWidget {
  const DialogStatusKerja({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(statusKerjaProvider);
    return _DaftarReferensi(
      judul: 'Status kerja',
      catatan: 'Status yang dinonaktifkan tidak bisa dipilih lagi, data lama tetap terbaca.',
      muat: data.when(
        data: (rows) => [
          for (final s in rows) _Baris(s.kode, s.nama, s.aktif, ''),
        ],
        loading: () => null,
        error: (e, _) => const [],
      ),
      galat: data.hasError ? 'Gagal memuat: ${data.error}' : null,
      pakaiDihitung: false,
      simpan: (b) async {
        await ref
            .read(repositoryProvider)
            .aturStatusKerja(b.kode, b.nama, b.aktif);
        ref.invalidate(statusKerjaProvider);
      },
    );
  }
}

class DialogJenisPeringatan extends ConsumerWidget {
  const DialogJenisPeringatan({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(jenisPeringatanProvider);
    return _DaftarReferensi(
      judul: 'Jenis surat peringatan',
      catatan: 'Masa berlaku dihitung dari tanggal surat. Jenis yang dinonaktifkan tidak bisa dipakai lagi, surat lama tetap terbaca.',
      labelAngka: 'Masa berlaku (hari)',
      muat: data.when(
        data: (rows) => [
          for (final j in rows)
            _Baris(
              j.kode,
              j.nama,
              j.aktif,
              'Berlaku ${j.berlakuHari} hari',
              angka: j.berlakuHari,
            ),
        ],
        loading: () => null,
        error: (e, _) => const [],
      ),
      galat: data.hasError ? 'Gagal memuat: ${data.error}' : null,
      pakaiDihitung: false,
      simpan: (b) async {
        await ref
            .read(repositoryProvider)
            .aturJenisPeringatan(b.kode, b.nama, b.angka ?? 180, b.aktif);
        ref.invalidate(jenisPeringatanProvider);
      },
    );
  }
}

class _Baris {
  const _Baris(
    this.kode,
    this.nama,
    this.aktif,
    this.ket, {
    this.dihitung,
    this.angka,
  });
  final String kode;
  final String nama;
  final bool aktif;
  final String ket;
  final bool? dihitung;
  final int? angka;
}

class _DaftarReferensi extends StatelessWidget {
  const _DaftarReferensi({
    required this.judul,
    required this.catatan,
    required this.muat,
    required this.pakaiDihitung,
    required this.simpan,
    this.galat,
    this.labelAngka,
  });
  final String? labelAngka;
  final String judul;
  final String catatan;
  final String? galat;
  final List<_Baris>? muat;
  final bool pakaiDihitung;
  final Future<void> Function(_Baris) simpan;

  Future<void> _ubah(BuildContext context, [_Baris? b]) async {
    final pesan = ScaffoldMessenger.of(context);
    final h = await showDialog<_Baris>(
      context: context,
      builder: (_) =>
          _UbahBaris(b, pakaiDihitung: pakaiDihitung, labelAngka: labelAngka),
    );
    if (h == null) return;
    try {
      await simpan(h);
    } catch (e) {
      pesan.showSnackBar(
        SnackBar(
          content: Text(
            'Gagal: ${e.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(judul),
    content: SizedBox(
      width: 440,
      child: muat == null
          ? const SizedBox(
              height: 80,
              child: Center(child: CircularProgressIndicator()),
            )
          : ListView(
              shrinkWrap: true,
              children: [
                Text(catatan, style: Theme.of(context).textTheme.bodySmall),
                if (galat != null) Text(galat!),
                for (final b in muat!)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(b.aktif ? b.nama : '${b.nama} (nonaktif)'),
                    subtitle: b.ket.isEmpty ? null : Text(b.ket),
                    trailing: IconButton(
                      tooltip: 'Ubah ${b.nama}',
                      icon: const Icon(Icons.edit_outlined),
                      onPressed: () => _ubah(context, b),
                    ),
                  ),
              ],
            ),
    ),
    actions: [
      TextButton.icon(
        icon: const Icon(Icons.add),
        label: const Text('Tambah'),
        onPressed: () => _ubah(context),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Tutup'),
      ),
    ],
  );
}

class _UbahBaris extends StatefulWidget {
  const _UbahBaris(this.b, {required this.pakaiDihitung, this.labelAngka});
  final String? labelAngka;
  final _Baris? b;
  final bool pakaiDihitung;
  @override
  State<_UbahBaris> createState() => _UbahBarisState();
}

class _UbahBarisState extends State<_UbahBaris> {
  late final _kode = TextEditingController(text: widget.b?.kode ?? '');
  late final _nama = TextEditingController(text: widget.b?.nama ?? '');
  late bool _aktif = widget.b?.aktif ?? true;
  late bool _dihitung = widget.b?.dihitung ?? true;
  late final _angka = TextEditingController(text: '${widget.b?.angka ?? ''}');
  String? _salah;

  @override
  void dispose() {
    _kode.dispose();
    _nama.dispose();
    _angka.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.b == null ? 'Tambah' : widget.b!.nama),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _kode,
            enabled: widget.b == null,
            decoration: const InputDecoration(
              labelText: 'Kode (huruf kecil dan garis bawah)',
            ),
          ),
          TextField(
            controller: _nama,
            decoration: InputDecoration(labelText: 'Nama', errorText: _salah),
          ),
          if (widget.labelAngka != null)
            TextField(
              controller: _angka,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: widget.labelAngka),
            ),
          if (widget.pakaiDihitung)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Dihitung sebagai percobaan'),
              value: _dihitung,
              onChanged: (v) => setState(() => _dihitung = v),
            ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Aktif'),
            value: _aktif,
            onChanged: (v) => setState(() => _aktif = v),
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
        onPressed: () {
          if (_kode.text.trim().isEmpty || _nama.text.trim().isEmpty) {
            setState(() => _salah = 'Isi kode dan nama');
            return;
          }
          if (widget.labelAngka != null && int.tryParse(_angka.text) == null) {
            setState(() => _salah = '${widget.labelAngka} harus angka');
            return;
          }
          Navigator.pop(
            context,
            _Baris(
              _kode.text.trim(),
              _nama.text.trim(),
              _aktif,
              '',
              dihitung: widget.pakaiDihitung ? _dihitung : null,
              angka: int.tryParse(_angka.text),
            ),
          );
        },
        child: const Text('Simpan'),
      ),
    ],
  );
}
