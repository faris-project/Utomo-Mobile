import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';
import 'stok_page.dart' show ScanStokPage;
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

/// Cocokkan satu pesanan dengan kodenya; mengembalikan pesan hasil untuk snackbar.
Future<String> _ambil(WidgetRef ref, String pengirimanId, String raw) async {
  final kode = kodePesananDariIsi(raw);
  try {
    await ref.read(repositoryProvider).ambilPesanan(pengirimanId, kode);
    ref.invalidate(pengirimanProvider);
    return '$kode diambil.';
  } catch (e) {
    return e.toString().replaceFirst('Exception: ', '');
  }
}

/// Alternatif scan: kurir mengetik kode yang tercetak di bawah QR.
Future<void> ketikKodeAmbil(
  BuildContext context,
  WidgetRef ref,
  String pengirimanId,
) async {
  final hasil = await showDialog<String>(
    context: context,
    builder: (_) => const _DialogTeks(
      judul: 'Ketik kode pesanan',
      label: 'Kode, mis. PSN-0042',
      aksi: 'Ambil',
      kapital: true,
    ),
  );
  if (hasil == null || !context.mounted) return;
  final pesan = await _ambil(ref, pengirimanId, hasil);
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(pesan)));
}

/// Dialog satu isian teks. Controller dimiliki State supaya baru dibuang setelah
/// animasi tutup selesai.
class _DialogTeks extends StatefulWidget {
  const _DialogTeks({
    required this.judul,
    required this.label,
    required this.aksi,
    this.kapital = false,
  });
  final String judul;
  final String label;
  final String aksi;
  final bool kapital;

  @override
  State<_DialogTeks> createState() => _DialogTeksState();
}

class _DialogTeksState extends State<_DialogTeks> {
  final _teks = TextEditingController();

  @override
  void dispose() {
    _teks.dispose();
    super.dispose();
  }

  void _kirim() {
    if (_teks.text.trim().isNotEmpty) {
      Navigator.of(context).pop(_teks.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.judul),
    content: TextField(
      controller: _teks,
      autofocus: true,
      textCapitalization: widget.kapital
          ? TextCapitalization.characters
          : TextCapitalization.sentences,
      decoration: InputDecoration(labelText: widget.label),
      onChanged: (_) => setState(() {}),
      onSubmitted: (_) => _kirim(),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: _teks.text.trim().isEmpty ? null : _kirim,
        child: Text(widget.aksi),
      ),
    ],
  );
}

/// Scan QR pesanan saat ambil barang. Tiap kode yang cocok menandai satu tujuan diambil.
class ScanAmbilPage extends ConsumerStatefulWidget {
  const ScanAmbilPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<ScanAmbilPage> createState() => _ScanAmbilPageState();
}

class _ScanAmbilPageState extends ConsumerState<ScanAmbilPage> {
  final _terakhir = <String, DateTime>{};

  Future<void> _proses(String raw) async {
    final sekarang = DateTime.now();
    final lalu = _terakhir[raw];
    if (lalu != null &&
        sekarang.difference(lalu) < const Duration(seconds: 2)) {
      return; // kamera membaca QR yang sama berkali-kali
    }
    _terakhir[raw] = sekarang;
    final pesan = await _ambil(ref, widget.id, raw);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(pesan)));
  }

  @override
  Widget build(BuildContext context) {
    final g = ref
        .watch(pengirimanProvider)
        .value
        ?.where((x) => x.id == widget.id)
        .firstOrNull;
    final t = Theme.of(context).textTheme;
    final diambil = g?.stops.where((s) => s.diambil).length ?? 0;
    final total = g?.stops.length ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Scan pesanan')),
      body: KolomTengah(
        child: Column(
          children: [
            if (ScanStokPage.pakaiKamera)
              SizedBox(
                height: 240,
                child: MobileScanner(
                  onDetect: (cap) {
                    for (final b in cap.barcodes) {
                      final v = b.rawValue;
                      if (v != null) _proses(v);
                    }
                  },
                  errorBuilder: (context, error) => const Center(
                    child: Text('Kamera tidak tersedia. Ketik kode pesanan.'),
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '$diambil dari $total pesanan diambil',
                      style: t.titleSmall,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: () => ketikKodeAmbil(context, ref, widget.id),
                    icon: const Icon(Icons.keyboard_outlined),
                    label: const Text('Ketik kode'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final s in g?.stops ?? const <PengirimanStop>[])
                    ListTile(
                      leading: Icon(
                        s.diambil
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        color: s.diambil ? warnaBaik : warnaNetral,
                      ),
                      title: Text('${s.urutan}. ${s.customerNama}'),
                      subtitle: Text(s.kode ?? '', style: t.bodySmall),
                    ),
                ],
              ),
            ),
            if (total > 0 && diambil == total)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'Semua pesanan sudah diambil. Kembali untuk menekan Berangkat.',
                  style: t.bodyMedium,
                ),
              ),
          ],
        ),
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
    final hasil = await showDialog<String>(
      context: context,
      builder: (_) => _DialogTeks(
        judul: 'Gagal kirim ke ${s.customerNama}',
        label: 'Alasan',
        aksi: 'Simpan',
      ),
    );
    if (hasil == null || !context.mounted) return;
    await _aksi(
      context,
      ref,
      () => ref
          .read(repositoryProvider)
          .selesaikanStop(s.id, terkirim: false, catatan: hasil),
    );
  }

  Future<void> _ganti(BuildContext context, WidgetRef ref, Pengiriman g) async {
    final kurir = [
      for (final u in ref.read(penggunaProvider).value ?? const <Pengguna>[])
        if (u.role == UserRole.miles && u.aktif && u.id != g.kurirId) u,
    ];
    final pilih = await showDialog<String>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('Ganti kurir'),
        children: [
          if (kurir.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 8),
              child: Text('Tidak ada kurir lain yang aktif.'),
            ),
          for (final u in kurir)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, u.id),
              child: Text(u.nama),
            ),
        ],
      ),
    );
    if (pilih == null || !context.mounted) return;
    await _aksi(
      context,
      ref,
      () => ref.read(repositoryProvider).gantiKurir(g.id, pilih),
    );
  }

  Future<void> _batal(BuildContext context, WidgetRef ref, Pengiriman g) async {
    final alasan = await showDialog<String>(
      context: context,
      builder: (_) => const _DialogTeks(
        judul: 'Batalkan pengiriman',
        label: 'Alasan',
        aksi: 'Batalkan',
      ),
    );
    if (alasan == null || !context.mounted) return;
    await _aksi(
      context,
      ref,
      () => ref.read(repositoryProvider).batalkanPengiriman(g.id, alasan),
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
                      onPressed: g.stops.every((s) => s.diambil)
                          ? () => _aksi(
                              context,
                              ref,
                              () => ref
                                  .read(repositoryProvider)
                                  .berangkatPengiriman(g.id),
                            )
                          : null,
                      child: const Text('Berangkat'),
                    ),
                ],
              ),
            ),
            if (g.status != PengirimanStatus.selesai &&
                (saya?.role.bisaAturPengiriman ?? false))
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (g.status == PengirimanStatus.disiapkan)
                      OutlinedButton.icon(
                        onPressed: () => _ganti(context, ref, g),
                        icon: const Icon(Icons.swap_horiz),
                        label: const Text('Ganti kurir'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () => _batal(context, ref, g),
                      icon: const Icon(Icons.cancel_outlined),
                      label: const Text('Batalkan pengiriman'),
                    ),
                  ],
                ),
              ),
            if (g.status == PengirimanStatus.disiapkan)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Ambil barang: ${g.stops.where((s) => s.diambil).length} dari ${g.stops.length} pesanan sudah dicocokkan.'
                      '${milikKurir ? '' : ' Menunggu kurir.'}',
                      style: t.bodySmall,
                    ),
                    if (milikKurir)
                      Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            FilledButton.icon(
                              onPressed: () => Navigator.of(context).push<void>(
                                MaterialPageRoute(
                                  builder: (_) => ScanAmbilPage(id: g.id),
                                ),
                              ),
                              icon: const Icon(Icons.qr_code_scanner),
                              label: const Text('Scan QR'),
                            ),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  ketikKodeAmbil(context, ref, g.id),
                              icon: const Icon(Icons.keyboard_outlined),
                              label: const Text('Ketik kode'),
                            ),
                          ],
                        ),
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
                        LabelStatus(
                          g.status == PengirimanStatus.disiapkan
                              ? (s.diambil ? 'Sudah diambil' : 'Belum diambil')
                              : s.status.label,
                          g.status == PengirimanStatus.disiapkan
                              ? (s.diambil ? warnaBaik : warnaPerhatian)
                              : _warnaStop(s.status),
                        ),
                      ],
                    ),
                    if (s.kode != null || s.alamat != null)
                      Text(
                        [
                          if (s.kode != null) s.kode!,
                          if (s.alamat != null) s.alamat!,
                        ].join(' · '),
                        style: t.bodySmall,
                      ),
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
