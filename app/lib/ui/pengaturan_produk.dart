import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';
import 'theme.dart';

/// Katalog SKU dan harga. Hanya owner dan Branch Manager yang membukanya.
class PengaturanProduk extends ConsumerWidget {
  const PengaturanProduk({super.key});

  Future<void> _ubah(BuildContext context, WidgetRef ref, Produk? p) async {
    final hasil = await showDialog<Produk>(
      context: context,
      builder: (_) => _FormProduk(awal: p),
    );
    if (hasil == null || !context.mounted) return;
    try {
      await ref.read(repositoryProvider).simpanProduk(hasil);
      ref
        ..invalidate(produkSemuaProvider)
        ..invalidate(produkProvider);
    } catch (e) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Gagal menyimpan: ${e.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(produkSemuaProvider);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pengaturan produk'),
        actions: [
          IconButton(
            tooltip: 'Tambah SKU',
            icon: const Icon(Icons.add),
            onPressed: () => _ubah(context, ref, null),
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
                        'Perubahan berlaku untuk semua cabang. Pesanan yang sudah dibuat tidak berubah harganya.',
                        style: t.bodySmall,
                      ),
                    ),
                    for (final p in rows)
                      ListTile(
                        title: Text(p.nama, style: t.titleSmall),
                        subtitle: Text(
                          '${p.kode} · per ${p.satuan}',
                          style: t.bodySmall,
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              rupiahPenuh(p.hargaDefault),
                              style: t.titleSmall,
                            ),
                            LabelStatus(
                              p.aktif ? 'Aktif' : 'Nonaktif',
                              p.aktif ? warnaBaik : warnaNetral,
                            ),
                          ],
                        ),
                        onTap: () => _ubah(context, ref, p),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _FormProduk extends StatefulWidget {
  const _FormProduk({this.awal});
  final Produk? awal;

  @override
  State<_FormProduk> createState() => _FormProdukState();
}

class _FormProdukState extends State<_FormProduk> {
  final _kunci = GlobalKey<FormState>();
  late final _kode = TextEditingController(text: widget.awal?.kode);
  late final _nama = TextEditingController(text: widget.awal?.nama);
  late final _satuan = TextEditingController(text: widget.awal?.satuan);
  late final _harga = TextEditingController(
    text: widget.awal == null
        ? ''
        : widget.awal!.hargaDefault.round().toString(),
  );
  late bool _aktif = widget.awal?.aktif ?? true;

  @override
  void dispose() {
    for (final c in [_kode, _nama, _satuan, _harga]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _wajib(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null;

  void _simpan() {
    if (!_kunci.currentState!.validate()) return;
    Navigator.of(context).pop(
      Produk(
        id: widget.awal?.id ?? '',
        kode: _kode.text.trim().toUpperCase(),
        nama: _nama.text.trim(),
        satuan: _satuan.text.trim(),
        hargaDefault: double.parse(_harga.text.trim()),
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
              decoration: const InputDecoration(labelText: 'Harga (Rp)'),
              validator: (v) {
                final n = double.tryParse((v ?? '').trim());
                return n == null || n < 0 ? 'Isi angka, 0 atau lebih' : null;
              },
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
