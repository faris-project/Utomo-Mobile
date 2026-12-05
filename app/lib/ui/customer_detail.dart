import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/lokasi_aman.dart';
import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';
import 'pesanan_form.dart';
import 'retensi.dart';
import 'theme.dart';

Future<void> tampilkanDetailCustomer(BuildContext context, Customer c) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (_) => CustomerDetail(customer: c),
  );
}

/// Posisi GPS saat ini (menolak mock location); melempar [Exception] berpesan bila tidak bisa.
Future<LatLng> ambilPosisi() async => (await ambilLokasi()).posisi;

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
      final pos = await ambilLokasi();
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

  Future<void> _buka(Uri url, String gagal) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (await launchUrl(url, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    messenger.showSnackBar(SnackBar(content: Text(gagal)));
  }

  void _lihatSemua(String kecamatan) {
    ref.read(filterProvider.notifier).set(CustomerFilter(kecamatan: kecamatan));
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.customer;
    final t = Theme.of(context).textTheme;
    final peran = ref.watch(sessionProvider).value?.role;
    final sales = peran == UserRole.sales;
    // Satu kecamatan, terdekat dulu (yang belum punya lokasi di akhir).
    final lain = <Customer>[
      for (final o in ref.watch(customersProvider).value ?? const <Customer>[])
        if (o.id != c.id && c.kecamatan != null && o.kecamatan == c.kecamatan)
          o,
    ];
    if (c.lokasi != null) {
      double jarak(Customer o) => o.lokasi == null
          ? double.infinity
          : const Distance().distance(c.lokasi!, o.lokasi!);
      lain.sort((a, b) => jarak(a).compareTo(jarak(b)));
    }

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
                  : () => _buka(
                      linkWhatsapp(c.whatsapp!),
                      'WhatsApp tidak bisa dibuka dari perangkat ini.',
                    ),
            ),
            baris('Kode', c.kodeCustomer),
            baris(
              'Alamat',
              [
                c.alamat,
                c.desa,
                if (c.kecamatan != null) 'Kec. ${c.kecamatan}',
                c.kotaKab,
                c.provinsi,
              ].whereType<String>().where((e) => e.isNotEmpty).join(', '),
            ),
            baris(
              'SLS',
              [
                c.kodeSls,
                c.sls,
              ].whereType<String>().where((e) => e.isNotEmpty).join(' · '),
            ),
            baris('Produk', c.produk.join(', ')),
            baris('Potensi', '${rupiah(c.potensiOmzet)} / bulan'),
            baris(
              'Lokasi',
              c.titikAcuan == null
                  ? 'Belum diisi'
                  : (c.lokasiGps != null
                        ? 'Buka di Maps (titik GPS lapangan)'
                        : 'Buka di Maps'),
              onTap: c.titikAcuan == null
                  ? null
                  : () => _buka(
                      linkPeta(c.titikAcuan!.latitude, c.titikAcuan!.longitude),
                      'Aplikasi peta tidak bisa dibuka dari perangkat ini.',
                    ),
            ),
            const Divider(),
            if (sales || (peran?.dashboardKomprehensif ?? false)) ...[
              const SizedBox(height: 8),
              DaftarBelanjaCustomer(customer: c),
              const SizedBox(height: 8),
              const Divider(),
            ],
            if (lain.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '${lain.length} customer lain di Kec. ${c.kecamatan}',
                style: t.titleSmall,
              ),
              for (final o in lain.take(5))
                InkWell(
                  onTap: () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    tampilkanDetailCustomer(nav.context, o);
                  },
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            o.nama,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 12),
                        LabelStatus(o.status.label, warnaStatus(o.status)),
                      ],
                    ),
                  ),
                ),
              if (lain.length > 5)
                TextButton(
                  onPressed: () => _lihatSemua(c.kecamatan!),
                  child: Text('Lihat semua ${lain.length}'),
                ),
              const Divider(),
            ],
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
