import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'customer_detail.dart' show ambilPosisi;

const daftarProduk = ['C-Truss', 'Spandex', 'Bondex', 'Reng', 'Screw'];

class CustomerForm extends ConsumerStatefulWidget {
  const CustomerForm({super.key});

  @override
  ConsumerState<CustomerForm> createState() => _CustomerFormState();
}

class _CustomerFormState extends ConsumerState<CustomerForm> {
  final _form = GlobalKey<FormState>();
  final _nama = TextEditingController();
  final _pemilik = TextEditingController();
  final _wa = TextEditingController();
  final _alamat = TextEditingController();
  final _potensi = TextEditingController();
  Kategori _kategori = Kategori.tokoBangunan;
  CustomerStatus _status = CustomerStatus.prospek;
  final _produk = <String>{};
  LatLng? _lokasi;
  bool _gps = false;
  bool _simpan = false;

  @override
  void dispose() {
    for (final c in [_nama, _pemilik, _wa, _alamat, _potensi]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _ambilLokasi() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _gps = true);
    try {
      final p = await ambilPosisi();
      if (mounted) setState(() => _lokasi = p);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _gps = false);
    }
  }

  Future<void> _kirim() async {
    if (!_form.currentState!.validate()) return;
    final profile = ref.read(sessionProvider).value;
    if (profile == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    setState(() => _simpan = true);
    try {
      await ref
          .read(repositoryProvider)
          .addCustomer(
            CustomerBaru(
              nama: _nama.text.trim(),
              pemilik: _pemilik.text.trim().isEmpty
                  ? null
                  : _pemilik.text.trim(),
              whatsapp: _wa.text.trim().isEmpty ? null : _wa.text.trim(),
              alamat: _alamat.text.trim().isEmpty ? null : _alamat.text.trim(),
              kategori: _kategori,
              status: _status,
              produk: _produk.toList(),
              potensiOmzet:
                  double.tryParse(_potensi.text.replaceAll('.', '')) ?? 0,
              lokasi: _lokasi,
            ),
            profile,
          );
      nav.pop(true);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Gagal menyimpan: ${e.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
      if (mounted) setState(() => _simpan = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 14);
    return Scaffold(
      appBar: AppBar(title: const Text('Customer baru')),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _nama,
              decoration: const InputDecoration(
                labelText: 'Nama toko / perusahaan *',
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Nama wajib diisi' : null,
            ),
            gap,
            TextFormField(
              controller: _pemilik,
              decoration: const InputDecoration(
                labelText: 'Nama pemilik / PIC',
              ),
            ),
            gap,
            TextFormField(
              controller: _wa,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'No. WhatsApp'),
              validator: (v) {
                final s = (v ?? '').trim();
                if (s.isEmpty) return null;
                return RegExp(r'^\+?[0-9]{8,15}$').hasMatch(s)
                    ? null
                    : 'Nomor tidak valid (8–15 digit)';
              },
            ),
            gap,
            TextFormField(
              controller: _alamat,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Alamat'),
            ),
            gap,
            DropdownButtonFormField<Kategori>(
              initialValue: _kategori,
              decoration: const InputDecoration(labelText: 'Kategori'),
              items: [
                for (final k in Kategori.values)
                  DropdownMenuItem(value: k, child: Text(k.label)),
              ],
              onChanged: (v) => setState(() => _kategori = v!),
            ),
            gap,
            DropdownButtonFormField<CustomerStatus>(
              initialValue: _status,
              decoration: const InputDecoration(labelText: 'Status'),
              items: [
                for (final s in CustomerStatus.values)
                  DropdownMenuItem(value: s, child: Text(s.label)),
              ],
              onChanged: (v) => setState(() => _status = v!),
            ),
            gap,
            Text('Produk', style: Theme.of(context).textTheme.labelLarge),
            Wrap(
              spacing: 8,
              children: [
                for (final p in daftarProduk)
                  FilterChip(
                    label: Text(p),
                    selected: _produk.contains(p),
                    onSelected: (on) =>
                        setState(() => on ? _produk.add(p) : _produk.remove(p)),
                  ),
              ],
            ),
            gap,
            TextFormField(
              controller: _potensi,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Potensi omzet per bulan (Rp)',
              ),
              validator: (v) {
                final s = (v ?? '').replaceAll('.', '').trim();
                if (s.isEmpty) return null;
                final n = double.tryParse(s);
                return (n == null || n < 0) ? 'Isi angka positif' : null;
              },
            ),
            gap,
            OutlinedButton.icon(
              onPressed: _gps ? null : _ambilLokasi,
              icon: _gps
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location),
              label: Text(
                _lokasi == null
                    ? 'Ambil lokasi GPS saat ini'
                    : 'Lokasi: ${_lokasi!.latitude.toStringAsFixed(5)}, ${_lokasi!.longitude.toStringAsFixed(5)}',
              ),
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _simpan ? null : _kirim,
              child: _simpan
                  ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }
}
