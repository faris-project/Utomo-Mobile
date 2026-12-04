import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';
import 'pesanan_form.dart';
import 'theme.dart';

Future<void> tampilkanDetailCustomer(BuildContext context, Customer c) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => CustomerDetail(customer: c),
  );
}

/// Ambil posisi GPS saat ini; melempar [Exception] berpesan bila tidak bisa.
Future<LatLng> ambilPosisi() async {
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw Exception('Layanan lokasi (GPS) belum aktif.');
  }
  var izin = await Geolocator.checkPermission();
  if (izin == LocationPermission.denied) {
    izin = await Geolocator.requestPermission();
  }
  if (izin == LocationPermission.denied ||
      izin == LocationPermission.deniedForever) {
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
      final r = await ref
          .read(repositoryProvider)
          .checkIn(widget.customer, pos, profile);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            r.valid
                ? 'Check-in valid (${r.jarakM.toStringAsFixed(0)} m dari customer).'
                : 'Check-in tercatat, tapi TIDAK valid: ${r.jarakM.isFinite ? '${r.jarakM.toStringAsFixed(0)} m' : 'lokasi customer belum ada'} '
                      'dari customer (maks 100 m).',
          ),
        ),
      );
      ref.invalidate(salesStatProvider);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    } finally {
      if (mounted) setState(() => _sibuk = false);
    }
  }

  void _buatPesanan() {
    final nav = Navigator.of(context);
    nav.pop();
    nav.push<bool>(
      MaterialPageRoute(builder: (_) => PesananForm(customer: widget.customer)),
    );
  }

  Future<void> _bukaWhatsapp(String nomor) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (await launchUrl(
        linkWhatsapp(nomor),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    messenger.showSnackBar(
      const SnackBar(
        content: Text('WhatsApp tidak bisa dibuka dari perangkat ini.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.customer;
    final t = Theme.of(context).textTheme;
    final sales = ref.watch(sessionProvider).value?.role == UserRole.sales;

    Widget baris(String label, String? nilai, {VoidCallback? onTap}) {
      if (nilai == null || nilai.isEmpty) return const SizedBox.shrink();
      return InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 92, child: Text(label, style: t.bodySmall)),
                Expanded(
                  child: Text(
                    nilai,
                    style: onTap == null
                        ? null
                        : t.bodyMedium?.copyWith(
                            color: Theme.of(context).colorScheme.primary,
                            decoration: TextDecoration.underline,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(c.nama, style: t.titleLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(c.kategori.label, style: t.bodyMedium),
                LabelStatus(c.status.label, warnaStatus(c.status)),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(),
            baris('Pemilik', c.pemilik),
            baris(
              'WhatsApp',
              c.whatsapp,
              onTap: c.whatsapp == null
                  ? null
                  : () => _bukaWhatsapp(c.whatsapp!),
            ),
            baris(
              'Alamat',
              [
                c.alamat,
                if (c.kecamatan != null) 'Kec. ${c.kecamatan}',
              ].whereType<String>().join(' · '),
            ),
            baris('Produk', c.produk.join(', ')),
            baris('Potensi', '${rupiah(c.potensiOmzet)} / bulan'),
            baris(
              'Lokasi GPS',
              c.lokasi == null
                  ? 'Belum diisi'
                  : '${c.lokasi!.latitude.toStringAsFixed(5)}, ${c.lokasi!.longitude.toStringAsFixed(5)}',
            ),
            const Divider(),
            const SizedBox(height: 12),
            Row(
              children: [
                if (sales) ...[
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _buatPesanan,
                      child: const Text('Buat pesanan'),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: FilledButton(
                    onPressed: _sibuk ? null : _checkIn,
                    child: _sibuk
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Text('Check-in'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
