import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';
import 'theme.dart';

String _pesanGagal(Object e) =>
    'Gagal menyimpan: ${e.toString().replaceFirst('Exception: ', '')}';

String? _wajib(String? v) =>
    (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null;

String? _angka(String? v) {
  final n = double.tryParse((v ?? '').trim());
  return n == null || n < 0 ? 'Isi angka, 0 atau lebih' : null;
}

/// Owner: katalog global (SKU, harga dasar, batas bawah).
/// BM: harga cabangnya, tidak boleh di bawah batas bawah, dan kampanye.
class PengaturanProduk extends ConsumerWidget {
  const PengaturanProduk({super.key});

  Future<void> _simpan(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() kerja,
  ) async {
    try {
      await kerja();
      ref
        ..invalidate(produkSemuaProvider)
        ..invalidate(produkProvider);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_pesanGagal(e))));
    }
  }

  Future<void> _ubahSku(BuildContext context, WidgetRef ref, Produk? p) async {
    final hasil = await showDialog<Produk>(
      context: context,
      builder: (_) => _FormSku(awal: p),
    );
    if (hasil == null || !context.mounted) return;
    await _simpan(
      context,
      ref,
      () => ref.read(repositoryProvider).simpanProduk(hasil),
    );
  }

  Future<void> _ubahHargaCabang(
    BuildContext context,
    WidgetRef ref,
    Produk p,
    String cabangId,
  ) async {
    final harga = await showDialog<double>(
      context: context,
      builder: (_) => _FormHargaCabang(produk: p),
    );
    if (harga == null || !context.mounted) return;
    await _simpan(
      context,
      ref,
      () =>
          ref.read(repositoryProvider).simpanHargaCabang(p.id, cabangId, harga),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(sessionProvider).value;
    final data = ref.watch(produkSemuaProvider);
    final t = Theme.of(context).textTheme;
    final owner = profile?.role.bisaAturSku ?? false;
    final cabang = profile?.cabangId;
    return Scaffold(
      appBar: AppBar(
        title: Text(owner ? 'Pengaturan produk' : 'Harga cabang'),
        actions: [
          if (owner)
            IconButton(
              tooltip: 'Tambah SKU',
              icon: const Icon(Icons.add),
              onPressed: () => _ubahSku(context, ref, null),
            ),
          if (cabang != null)
            IconButton(
              tooltip: 'Kampanye',
              icon: const Icon(Icons.local_offer_outlined),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const KampanyePage()),
              ),
            ),
        ],
      ),
      body: data.when(
        loading: () => const RangkaDaftar(),
        error: (e, _) => StatusError(
          apa: 'katalog produk',
          error: e,
          onCoba: () => ref.invalidate(produkSemuaProvider),
        ),
        data: (rows) => rows.isEmpty
            ? const StatusKosong(
                judul: 'Belum ada SKU',
                pesan: 'Tambahkan SKU pertama dengan tombol + di atas.',
              )
            : KolomTengah(
                child: ListView(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Text(
                        owner
                            ? 'Harga dasar dan batas bawah berlaku untuk semua cabang. Tiap BM mengatur harga cabangnya, minimal sebesar batas bawah.'
                            : 'Harga ini dipakai di semua pesanan cabang Anda dan tidak boleh di bawah batas bawah. Untuk harga lebih rendah, buat kampanye.',
                        style: t.bodySmall,
                      ),
                    ),
                    for (final p in rows)
                      ListTile(
                        title: Text(p.nama, style: t.titleSmall),
                        subtitle: Text(
                          '${p.kode} · per ${p.satuan} · batas bawah ${rupiahPenuh(p.hargaMinimum)}',
                          style: t.bodySmall,
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              rupiahPenuh(owner ? p.hargaDefault : p.harga),
                              style: t.titleSmall,
                            ),
                            LabelStatus(
                              !p.aktif
                                  ? 'Nonaktif'
                                  : p.kampanye
                                  ? 'Kampanye'
                                  : 'Aktif',
                              !p.aktif
                                  ? warnaNetral
                                  : p.kampanye
                                  ? warnaPerhatian
                                  : warnaBaik,
                            ),
                          ],
                        ),
                        onTap: owner
                            ? () => _ubahSku(context, ref, p)
                            : cabang == null
                            ? null
                            : () => _ubahHargaCabang(context, ref, p, cabang),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _FormSku extends StatefulWidget {
  const _FormSku({this.awal});
  final Produk? awal;

  @override
  State<_FormSku> createState() => _FormSkuState();
}

class _FormSkuState extends State<_FormSku> {
  final _kunci = GlobalKey<FormState>();
  late final _kode = TextEditingController(text: widget.awal?.kode);
  late final _nama = TextEditingController(text: widget.awal?.nama);
  late final _satuan = TextEditingController(text: widget.awal?.satuan);
  late final _harga = TextEditingController(
    text: widget.awal == null
        ? ''
        : widget.awal!.hargaDefault.round().toString(),
  );
  late final _batas = TextEditingController(
    text: widget.awal == null
        ? ''
        : widget.awal!.hargaMinimum.round().toString(),
  );
  late bool _aktif = widget.awal?.aktif ?? true;

  @override
  void dispose() {
    for (final c in [_kode, _nama, _satuan, _harga, _batas]) {
      c.dispose();
    }
    super.dispose();
  }

  void _simpan() {
    if (!_kunci.currentState!.validate()) return;
    Navigator.of(context).pop(
      Produk(
        id: widget.awal?.id ?? '',
        kode: _kode.text.trim().toUpperCase(),
        nama: _nama.text.trim(),
        satuan: _satuan.text.trim(),
        hargaDefault: double.parse(_harga.text.trim()),
        hargaMinimum: double.parse(_batas.text.trim()),
        aktif: _aktif,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.awal == null ? 'Tambah SKU' : 'Ubah SKU'),
    content: SingleChildScrollView(
      child: Form(
        key: _kunci,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _kode,
              enabled: widget.awal == null,
              decoration: const InputDecoration(labelText: 'Kode'),
              validator: _wajib,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nama,
              decoration: const InputDecoration(labelText: 'Nama'),
              validator: _wajib,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _satuan,
              decoration: const InputDecoration(
                labelText: 'Satuan (batang, lembar, dus)',
              ),
              validator: _wajib,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _harga,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Harga dasar (Rp)'),
              validator: _angka,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _batas,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Batas bawah, semua cabang (Rp)',
              ),
              validator: _angka,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Aktif'),
              subtitle: const Text('Nonaktif: tidak muncul di pesanan baru'),
              value: _aktif,
              onChanged: (v) => setState(() => _aktif = v),
            ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Batal'),
      ),
      FilledButton(onPressed: _simpan, child: const Text('Simpan')),
    ],
  );
}

class _FormHargaCabang extends StatefulWidget {
  const _FormHargaCabang({required this.produk});
  final Produk produk;

  @override
  State<_FormHargaCabang> createState() => _FormHargaCabangState();
}

class _FormHargaCabangState extends State<_FormHargaCabang> {
  final _kunci = GlobalKey<FormState>();
  late final _harga = TextEditingController(
    text: (widget.produk.hargaCabang ?? widget.produk.hargaDefault)
        .round()
        .toString(),
  );

  @override
  void dispose() {
    _harga.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.produk;
    return AlertDialog(
      title: Text('Harga ${p.nama}'),
      content: Form(
        key: _kunci,
        child: TextFormField(
          controller: _harga,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: 'Harga cabang per ${p.satuan} (Rp)',
            helperText: 'Batas bawah ${rupiahPenuh(p.hargaMinimum)}',
          ),
          validator: (v) {
            final salah = _angka(v);
            if (salah != null) return salah;
            return double.parse(v!.trim()) < p.hargaMinimum
                ? 'Di bawah batas bawah'
                : null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: () {
            if (_kunci.currentState!.validate()) {
              Navigator.of(context).pop(double.parse(_harga.text.trim()));
            }
          },
          child: const Text('Simpan'),
        ),
      ],
    );
  }
}

/// Kampanye harga cabang. Selama aktif, harga kampanye boleh di bawah batas bawah.
class KampanyePage extends ConsumerWidget {
  const KampanyePage({super.key});

  Future<void> _ubah(BuildContext context, WidgetRef ref, Kampanye? k) async {
    final cabang = ref.read(sessionProvider).value?.cabangId;
    if (cabang == null) return;
    final produk = ref.read(produkSemuaProvider).value ?? const <Produk>[];
    final hasil = await showDialog<Kampanye>(
      context: context,
      builder: (_) => _FormKampanye(awal: k, produk: produk),
    );
    if (hasil == null || !context.mounted) return;
    try {
      await ref.read(repositoryProvider).simpanKampanye(hasil, cabang);
      ref
        ..invalidate(kampanyeProvider)
        ..invalidate(produkSemuaProvider)
        ..invalidate(produkProvider);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(_pesanGagal(e))));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(kampanyeProvider);
    final t = Theme.of(context).textTheme;
    final hariIni = DateTime.now();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Kampanye'),
        actions: [
          IconButton(
            tooltip: 'Tambah kampanye',
            icon: const Icon(Icons.add),
            onPressed: () => _ubah(context, ref, null),
          ),
        ],
      ),
      body: data.when(
        loading: () => const RangkaDaftar(),
        error: (e, _) => StatusError(
          apa: 'kampanye',
          error: e,
          onCoba: () => ref.invalidate(kampanyeProvider),
        ),
        data: (rows) => rows.isEmpty
            ? const StatusKosong(
                judul: 'Belum ada kampanye',
                pesan: 'Kampanye membuat harga di bawah batas bawah diizinkan untuk produk dan periode tertentu.',
              )
            : KolomTengah(
                child: ListView(
                  children: [
                    for (final k in rows)
                      ListTile(
                        title: Text(
                          '${k.nama} · ${k.produkNama}',
                          style: t.titleSmall,
                        ),
                        subtitle: Text(
                          '${tanggalPendek(k.mulai)} – ${tanggalPendek(k.selesai)}',
                          style: t.bodySmall,
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(rupiahPenuh(k.harga), style: t.titleSmall),
                            LabelStatus(
                              !k.aktif
                                  ? 'Nonaktif'
                                  : k.berjalanPada(hariIni)
                                  ? 'Berjalan'
                                  : k.mulai.isAfter(hariIni)
                                  ? 'Terjadwal'
                                  : 'Selesai',
                              k.aktif && k.berjalanPada(hariIni)
                                  ? warnaBaik
                                  : warnaNetral,
                            ),
                          ],
                        ),
                        onTap: () => _ubah(context, ref, k),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _FormKampanye extends StatefulWidget {
  const _FormKampanye({this.awal, required this.produk});
  final Kampanye? awal;
  final List<Produk> produk;

  @override
  State<_FormKampanye> createState() => _FormKampanyeState();
}

class _FormKampanyeState extends State<_FormKampanye> {
  final _kunci = GlobalKey<FormState>();
  late final _nama = TextEditingController(text: widget.awal?.nama);
  late final _harga = TextEditingController(
    text: widget.awal == null ? '' : widget.awal!.harga.round().toString(),
  );
  late String? _produkId = widget.awal?.produkId;
  late DateTime _mulai = widget.awal?.mulai ?? DateTime.now();
  late DateTime _selesai =
      widget.awal?.selesai ?? DateTime.now().add(const Duration(days: 7));
  late bool _aktif = widget.awal?.aktif ?? true;

  @override
  void dispose() {
    _nama.dispose();
    _harga.dispose();
    super.dispose();
  }

  Future<void> _tanggal(bool awal) async {
    final d = await showDatePicker(
      context: context,
      initialDate: awal ? _mulai : _selesai,
      firstDate: DateTime(2024),
      lastDate: DateTime(2100),
    );
    if (d == null) return;
    setState(() {
      if (awal) {
        _mulai = d;
        if (_selesai.isBefore(d)) _selesai = d;
      } else {
        _selesai = d.isBefore(_mulai) ? _mulai : d;
      }
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.awal == null ? 'Kampanye baru' : 'Ubah kampanye'),
    content: SingleChildScrollView(
      child: Form(
        key: _kunci,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _produkId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Produk'),
              items: [
                for (final p in widget.produk)
                  DropdownMenuItem(value: p.id, child: Text(p.nama)),
              ],
              validator: (v) => v == null ? 'Pilih produk' : null,
              onChanged: widget.awal == null
                  ? (v) => setState(() => _produkId = v)
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _nama,
              decoration: const InputDecoration(labelText: 'Nama kampanye'),
              validator: _wajib,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _harga,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Harga kampanye (Rp)',
              ),
              validator: _angka,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _tanggal(true),
                    child: Text('Mulai ${tanggalPendek(_mulai)}'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _tanggal(false),
                    child: Text('Selesai ${tanggalPendek(_selesai)}'),
                  ),
                ),
              ],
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
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: () {
          if (!_kunci.currentState!.validate()) return;
          final nama = widget.produk.firstWhere((p) => p.id == _produkId).nama;
          Navigator.of(context).pop(
            Kampanye(
              id: widget.awal?.id ?? '',
              produkId: _produkId!,
              produkNama: nama,
              nama: _nama.text.trim(),
              harga: double.parse(_harga.text.trim()),
              mulai: DateTime(_mulai.year, _mulai.month, _mulai.day),
              selesai: DateTime(_selesai.year, _selesai.month, _selesai.day),
              aktif: _aktif,
            ),
          );
        },
        child: const Text('Simpan'),
      ),
    ],
  );
}
