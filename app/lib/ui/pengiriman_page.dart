import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';
import 'theme.dart';

Color _warna(PengirimanStatus s) => switch (s) {
  PengirimanStatus.disiapkan => warnaNetral,
  PengirimanStatus.berangkat => warnaPerhatian,
  PengirimanStatus.selesai => warnaBaik,
};

Color _warnaStop(StopStatus s) => switch (s) {
  StopStatus.menunggu => warnaNetral,
  StopStatus.terkirim => warnaBaik,
  StopStatus.gagal => warnaBuruk,
};

/// Jalankan aksi lalu muat ulang pengiriman, pesanan, dan stok (stok keluar saat terkirim).
Future<void> _aksi(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() kerja,
) async {
  try {
    await kerja();
    ref
      ..invalidate(pengirimanProvider)
      ..invalidate(pesananProvider)
      ..invalidate(stokProvider);
  } catch (e) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Gagal: ${e.toString().replaceFirst('Exception: ', '')}'),
      ),
    );
  }
}

/// Kurir: tugas pengirimannya. Gudang dan manajemen: semua pengiriman cabang
/// dan penyusunan pengiriman baru.
class PengirimanPage extends ConsumerWidget {
  const PengirimanPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saya = ref.watch(sessionProvider).value;
    final data = ref.watch(pengirimanProvider);
    final t = Theme.of(context).textTheme;
    final kurir = saya?.role == UserRole.miles;
    return KolomTengah(
      child: Column(
        children: [
          if (saya?.role.bisaAturPengiriman ?? false)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(builder: (_) => const FormPengiriman()),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Buat pengiriman'),
                ),
              ),
            ),
          Expanded(
            child: data.when(
              loading: () => const RangkaDaftar(),
              error: (e, _) => StatusError(
                apa: 'daftar pengiriman',
                error: e,
                onCoba: () => ref.invalidate(pengirimanProvider),
              ),
              data: (rows) => rows.isEmpty
                  ? StatusKosong(
                      judul: 'Belum ada pengiriman',
                      pesan: kurir
                          ? 'Tugas pengiriman dari gudang akan muncul di sini.'
                          : 'Susun pengiriman dari pesanan yang sudah disetujui.',
                    )
                  : ListView(
                      children: [
                        for (final g in rows)
                          ListTile(
                            title: Text(
                              '${g.stops.length} tujuan',
                              style: t.titleSmall,
                            ),
                            subtitle: Text(
                              [
                                if (!kurir) g.kurirNama,
                                tanggalPendek(g.dibuat),
                                '${g.selesai}/${g.stops.length} selesai',
                              ].join(' · '),
                              style: t.bodySmall,
                            ),
                            trailing: LabelStatus(
                              g.status.label,
                              _warna(g.status),
                            ),
                            onTap: () => Navigator.of(context).push<void>(
                              MaterialPageRoute(
                                builder: (_) => PengirimanDetail(id: g.id),
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class PengirimanDetail extends ConsumerWidget {
  const PengirimanDetail({super.key, required this.id});
  final String id;

  Future<void> _gagal(
    BuildContext context,
    WidgetRef ref,
    PengirimanStop s,
  ) async {
    final alasan = TextEditingController();
    final hasil = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Gagal kirim ke ${s.customerNama}'),
        content: TextField(
          controller: alasan,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Alasan'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => alasan.text.trim().isEmpty
                ? null
                : Navigator.of(ctx).pop(alasan.text.trim()),
            child: const Text('Simpan'),
          ),
        ],
      ),
    );
    alasan.dispose();
    if (hasil == null || !context.mounted) return;
    await _aksi(
      context,
      ref,
      () => ref
          .read(repositoryProvider)
          .selesaikanStop(s.id, terkirim: false, catatan: hasil),
    );
  }

  Future<void> _navigasi(BuildContext context, PengirimanStop s) async {
    final url = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': '${s.customerNama} ${s.alamat ?? ''}'.trim(),
    });
    if (!await launchUrl(url, mode: LaunchMode.externalApplication) &&
        context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Tidak bisa membuka aplikasi peta.')),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saya = ref.watch(sessionProvider).value;
    final g = ref
        .watch(pengirimanProvider)
        .value
        ?.where((x) => x.id == id)
        .firstOrNull;
    final t = Theme.of(context).textTheme;
    if (g == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pengiriman')),
        body: const StatusKosong(
          judul: 'Pengiriman tidak ditemukan',
          pesan: 'Mungkin sudah tidak bisa Anda lihat.',
        ),
      );
    }
    final milikKurir = saya?.id == g.kurirId;
    final bisaBerangkat =
        g.status == PengirimanStatus.disiapkan &&
        (milikKurir || (saya?.role.bisaAturPengiriman ?? false));
    return Scaffold(
      appBar: AppBar(title: Text('Pengiriman ${tanggalPendek(g.dibuat)}')),
      body: KolomTengah(
        child: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Kurir: ${g.kurirNama}', style: t.titleSmall),
                        const SizedBox(height: 4),
                        LabelStatus(g.status.label, _warna(g.status)),
                        if (g.catatan != null) ...[
                          const SizedBox(height: 4),
                          Text(g.catatan!, style: t.bodySmall),
                        ],
                      ],
                    ),
                  ),
                  if (bisaBerangkat)
                    FilledButton(
                      onPressed: () => _aksi(
                        context,
                        ref,
                        () => ref
                            .read(repositoryProvider)
                            .berangkatPengiriman(g.id),
                      ),
                      child: const Text('Berangkat'),
                    ),
                ],
              ),
            ),
            const Divider(),
            for (final s in g.stops) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${s.urutan}. ${s.customerNama}',
                            style: t.titleSmall,
                          ),
                        ),
                        LabelStatus(s.status.label, _warnaStop(s.status)),
                      ],
                    ),
                    if (s.alamat != null) Text(s.alamat!, style: t.bodySmall),
                    const SizedBox(height: 4),
                    Text(
                      s.items
                          .map(
                            (i) =>
                                '${i.produkNama} ${i.qty.round()} ${i.satuan}',
                          )
                          .join(', '),
                      style: t.bodyMedium,
                    ),
                    Text(rupiahPenuh(s.total), style: t.bodySmall),
                    if (s.status == StopStatus.gagal && s.catatan != null)
                      Text('Alasan: ${s.catatan}', style: t.bodySmall),
                    if (milikKurir &&
                        g.status == PengirimanStatus.berangkat &&
                        s.status == StopStatus.menunggu)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            OutlinedButton(
                              onPressed: () => _navigasi(context, s),
                              child: const Text('Navigasi'),
                            ),
                            FilledButton(
                              onPressed: () => _aksi(
                                context,
                                ref,
                                () => ref
                                    .read(repositoryProvider)
                                    .selesaikanStop(s.id, terkirim: true),
                              ),
                              child: const Text('Terkirim'),
                            ),
                            TextButton(
                              onPressed: () => _gagal(context, ref, s),
                              child: const Text('Gagal'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1),
            ],
          ],
        ),
      ),
    );
  }
}

/// Pilih kurir dan pesanan disetujui; urutan tap = urutan tujuan.
class FormPengiriman extends ConsumerStatefulWidget {
  const FormPengiriman({super.key});

  @override
  ConsumerState<FormPengiriman> createState() => _FormPengirimanState();
}

class _FormPengirimanState extends ConsumerState<FormPengiriman> {
  final _dipilih = <String>[];
  final _catatan = TextEditingController();
  String? _kurir;
  bool _menyimpan = false;

  @override
  void dispose() {
    _catatan.dispose();
    super.dispose();
  }

  Future<void> _simpan() async {
    setState(() => _menyimpan = true);
    var ok = false;
    await _aksi(context, ref, () async {
      await ref
          .read(repositoryProvider)
          .buatPengiriman(
            kurirId: _kurir!,
            pesananIds: _dipilih,
            catatan: _catatan.text.trim().isEmpty ? null : _catatan.text.trim(),
          );
      ok = true;
    });
    if (!mounted) return;
    if (ok) {
      Navigator.of(context).pop();
    } else {
      setState(() => _menyimpan = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final kurir = [
      for (final u in ref.watch(penggunaProvider).value ?? const <Pengguna>[])
        if (u.role == UserRole.miles && u.aktif) u,
    ];
    final siap = ref.watch(siapKirimProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Buat pengiriman')),
      body: KolomTengah(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            DropdownButtonFormField<String>(
              initialValue: _kurir,
              decoration: const InputDecoration(labelText: 'Kurir'),
              items: [
                for (final u in kurir)
                  DropdownMenuItem(value: u.id, child: Text(u.nama)),
              ],
              onChanged: (v) => setState(() => _kurir = v),
            ),
            if (kurir.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  'Belum ada user berperan Kurir. Tambahkan lewat Kelola user.',
                  style: t.bodySmall,
                ),
              ),
            const SizedBox(height: 16),
            Text('Pesanan siap kirim', style: t.titleSmall),
            Text('Urutan tap menjadi urutan tujuan.', style: t.bodySmall),
            siap.when(
              loading: () => const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (e, _) => Text('Gagal memuat pesanan: $e'),
              data: (rows) => rows.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'Tidak ada pesanan disetujui yang belum dikirim.',
                        style: t.bodyMedium,
                      ),
                    )
                  : Column(
                      children: [
                        for (final o in rows)
                          CheckboxListTile(
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.leading,
                            value: _dipilih.contains(o.id),
                            onChanged: (v) => setState(
                              () => v == true
                                  ? _dipilih.add(o.id)
                                  : _dipilih.remove(o.id),
                            ),
                            title: Text(
                              _dipilih.contains(o.id)
                                  ? '${_dipilih.indexOf(o.id) + 1}. ${o.customerNama}'
                                  : o.customerNama,
                              style: t.titleSmall,
                            ),
                            subtitle: Text(
                              '${tanggalPendek(o.tanggal)} · ${o.items.length} produk · ${rupiahPenuh(o.total)}',
                              style: t.bodySmall,
                            ),
                          ),
                      ],
                    ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _catatan,
              decoration: const InputDecoration(
                labelText: 'Catatan (opsional)',
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _kurir == null || _dipilih.isEmpty || _menyimpan
                  ? null
                  : _simpan,
              child: const Text('Buat pengiriman'),
            ),
          ],
        ),
      ),
    );
  }
}
