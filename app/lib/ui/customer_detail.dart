import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'theme.dart';

Future<void> tampilkanDetailCustomer(BuildContext context, Customer c) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => CustomerDetail(customer: c),
  );
}

/// Ambil posisi GPS saat ini; melempar [Exception] berpesan bila tidak bisa.
Future<LatLng> ambilPosisi() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw Exception('Layanan lokasi (GPS) belum aktif.');
  }
  var izin = await Geolocator.checkPermission();
  if (izin == LocationPermission.denied) izin = await Geolocator.requestPermission();
  if (izin == LocationPermission.denied || izin == LocationPermission.deniedForever) {
    throw Exception('Izin lokasi ditolak. Aktifkan di pengaturan.');
  }
  final p = await Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
  );
  return LatLng(p.latitude, p.longitude);
}

class CustomerDetail extends ConsumerStatefulWidget {
  const CustomerDetail({super.key, required this.customer});
  final Customer customer;

  @override
  ConsumerState<CustomerDetail> createState() => _CustomerDetailState();
}

class _CustomerDetailState extends ConsumerState<CustomerDetail> {
  bool _sibuk = false;

  Future<void> _checkIn() async {
    final profile = ref.read(sessionProvider).value;
    if (profile == null) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sibuk = true);
    try {
      final pos = await ambilPosisi();
      final r = await ref.read(repositoryProvider).checkIn(widget.customer, pos, profile);
      messenger.showSnackBar(SnackBar(
        content: Text(r.valid
            ? 'Check-in valid (${r.jarakM.toStringAsFixed(0)} m dari customer).'
            : 'Check-in tercatat, tapi TIDAK valid: ${r.jarakM.isFinite ? '${r.jarakM.toStringAsFixed(0)} m' : 'lokasi customer belum ada'} '
                'dari customer (maks 100 m).'),
      ));
      ref.invalidate(salesStatProvider);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))));
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.customer;
    final t = Theme.of(context).textTheme;
    Widget baris(IconData i, String? v) => v == null || v.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(i, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text(v)),
            ]),
          );

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(c.nama, style: t.titleLarge),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            Chip(
              avatar: CircleAvatar(backgroundColor: warnaKategori(c.kategori), radius: 6),
              label: Text(c.kategori.label),
              visualDensity: VisualDensity.compact,
            ),
            Chip(
              avatar: CircleAvatar(backgroundColor: warnaStatus(c.status), radius: 6),
              label: Text(c.status.label),
              visualDensity: VisualDensity.compact,
            ),
          ]),
          const SizedBox(height: 8),
          baris(Icons.person_outline, c.pemilik),
          baris(Icons.chat_outlined, c.whatsapp),
          baris(Icons.place_outlined, [c.alamat, if (c.kecamatan != null) 'Kec. ${c.kecamatan}'].whereType<String>().join(' · ')),
          baris(Icons.inventory_2_outlined, c.produk.join(', ')),
          baris(Icons.payments_outlined, 'Potensi ${rupiah(c.potensiOmzet)} / bulan'),
          baris(Icons.my_location_outlined,
              c.lokasi == null ? 'Lokasi GPS belum diisi' : '${c.lokasi!.latitude.toStringAsFixed(5)}, ${c.lokasi!.longitude.toStringAsFixed(5)}'),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _sibuk ? null : _checkIn,
              icon: _sibuk
                  ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.where_to_vote_outlined),
              label: const Text('Check-in kunjungan'),
            ),
          ),
        ]),
      ),
    );
  }
}
