import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/models.dart';
import '../providers.dart';
import 'komponen.dart';

String _angka(double v) =>
    v == v.roundToDouble() ? '${v.round()}' : v.toString();

/// Stok cabang: saldo, dipesan, dan yang tersedia. Dari sini inventory menerima barang,
/// menghitung ulang (opname) dengan scan, dan mencetak label.
class StokPage extends ConsumerWidget {
  const StokPage({super.key});

  Future<void> _buka(
    BuildContext context,
    WidgetRef ref,
    Widget halaman,
  ) async {
    final pesan = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => halaman));
    if (pesan != null && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(pesan)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(sessionProvider).value;
    final data = ref.watch(stokProvider);
    final t = Theme.of(context).textTheme;
    final kelola = profile?.role.bisaKelolaStok ?? false;
    return data.when(
      loading: () => const RangkaDaftar(),
      error: (e, _) => StatusError(
        apa: 'stok',
        error: e,
        onCoba: () => ref.invalidate(stokProvider),
      ),
      data: (rows) => KolomTengah(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            if (kelola)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () =>
                          _buka(context, ref, const ScanStokPage()),
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('Terima barang'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () =>
                          _buka(context, ref, const ScanStokPage(opname: true)),
                      icon: const Icon(Icons.fact_check_outlined),
                      label: const Text('Hitung stok'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _buka(context, ref, const LabelPage()),
                      icon: const Icon(Icons.print_outlined),
                      label: const Text('Label'),
                    ),
                  ],
                ),
              ),
            if (rows.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'Belum ada produk aktif.',
                  textAlign: TextAlign.center,
                ),
              ),
            for (final s in rows)
              ListTile(
                title: Text(s.produk.nama, style: t.titleSmall),
                subtitle: Text(
                  '${s.produk.kode} · stok ${_angka(s.saldo)} · dipesan ${_angka(s.dipesan)}',
                  style: t.bodySmall,
                ),
                trailing: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${_angka(s.tersedia)} ${s.produk.satuan}',
                      style: t.titleSmall,
                    ),
                    Text('tersedia', style: t.bodySmall),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Terima barang (tiap scan menambah 1) atau opname (tiap scan menghitung 1 unit fisik).
class ScanStokPage extends ConsumerStatefulWidget {
  const ScanStokPage({super.key, this.opname = false});
  final bool opname;

  /// Dimatikan di uji widget: kamera tidak ada di lingkungan itu.
  static bool pakaiKamera = true;

  @override
  ConsumerState<ScanStokPage> createState() => _ScanStokPageState();
}

class _ScanStokPageState extends ConsumerState<ScanStokPage> {
  final _jumlah = <String, double>{}; // produkId -> jumlah (urut penambahan)
  final _terakhir = <String, DateTime>{};
  bool _simpan = false;

  List<Produk> _katalog(List<StokItem> stok) => [
    for (final s in stok) s.produk,
  ];

  void _tambahKode(String raw, List<StokItem> stok) {
    final kode = kodeDariLabel(raw);
    final p = _katalog(stok).where((p) => p.kode == kode).firstOrNull;
    final sekarang = DateTime.now();
    final lalu = _terakhir[raw];
    if (lalu != null &&
        sekarang.difference(lalu) < const Duration(milliseconds: 1500)) {
      return; // kamera membaca label yang sama berkali-kali
    }
    _terakhir[raw] = sekarang;
    if (p == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Label tidak dikenali: $raw')));
      return;
    }
    setState(() => _jumlah[p.id] = (_jumlah[p.id] ?? 0) + 1);
  }

  Future<void> _manual(List<StokItem> stok) async {
    final p = await showModalBottomSheet<Produk>(
      context: context,
      builder: (_) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final s in stok)
              ListTile(
                title: Text(s.produk.nama),
                subtitle: Text(s.produk.kode),
                onTap: () => Navigator.of(context).pop(s.produk),
              ),
          ],
        ),
      ),
    );
    if (p != null) setState(() => _jumlah[p.id] = (_jumlah[p.id] ?? 0) + 1);
  }

  Future<void> _kirim(List<StokItem> stok) async {
    final cabang = ref.read(sessionProvider).value?.cabangId;
    if (cabang == null || _jumlah.isEmpty) return;
    final saldo = {for (final s in stok) s.produk.id: s.saldo};
    final Map<String, double> data;
    if (widget.opname) {
      data = {
        for (final e in _jumlah.entries)
          if (e.value - (saldo[e.key] ?? 0) != 0)
            e.key: e.value - (saldo[e.key] ?? 0),
      };
      if (data.isEmpty) {
        Navigator.of(context).pop('Tidak ada selisih, stok sudah sesuai.');
        return;
      }
    } else {
      data = Map.of(_jumlah);
    }
    setState(() => _simpan = true);
    try {
      await ref
          .read(repositoryProvider)
          .catatStok(
            cabang,
            data,
            koreksi: widget.opname,
            catatan: widget.opname ? 'Opname' : null,
          );
      ref.invalidate(stokProvider);
      if (!mounted) return;
      Navigator.of(context).pop(
        widget.opname
            ? 'Opname tersimpan: ${data.length} produk dikoreksi.'
            : 'Barang masuk tersimpan: ${data.length} produk.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _simpan = false);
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
  Widget build(BuildContext context) {
    final data = ref.watch(stokProvider);
    final t = Theme.of(context).textTheme;
    final kamera = ScanStokPage.pakaiKamera;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.opname ? 'Hitung stok' : 'Terima barang'),
      ),
      body: data.when(
        loading: () => const RangkaDaftar(),
        error: (e, _) => StatusError(
          apa: 'stok',
          error: e,
          onCoba: () => ref.invalidate(stokProvider),
        ),
        data: (stok) {
          final per = {for (final s in stok) s.produk.id: s};
          return KolomTengah(
            child: Column(
              children: [
                if (kamera)
                  SizedBox(
                    height: 200,
                    child: MobileScanner(
                      onDetect: (cap) {
                        for (final b in cap.barcodes) {
                          final v = b.rawValue;
                          if (v != null) _tambahKode(v, stok);
                        }
                      },
                      errorBuilder: (context, error) => const Center(
                        child: Text(
                          'Kamera tidak tersedia. Tambah barang secara manual.',
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.opname
                              ? 'Scan tiap unit di rak. Jumlah fisik dibandingkan dengan stok sistem.'
                              : 'Scan label barang. Tiap scan menambah 1.',
                          style: t.bodySmall,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: () => _manual(stok),
                        icon: const Icon(Icons.add),
                        label: const Text('Manual'),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: _jumlah.isEmpty
                      ? const StatusKosong(
                          judul: 'Belum ada barang',
                          pesan: 'Scan label atau tekan Manual untuk menambah.',
                        )
                      : ListView(
                          children: [
                            for (final e in _jumlah.entries)
                              ListTile(
                                title: Text(
                                  per[e.key]!.produk.nama,
                                  style: t.titleSmall,
                                ),
                                subtitle: Text(
                                  widget.opname
                                      ? 'Sistem ${_angka(per[e.key]!.saldo)} · selisih ${_angka(e.value - per[e.key]!.saldo)}'
                                      : per[e.key]!.produk.kode,
                                  style: t.bodySmall,
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      tooltip: 'Kurangi',
                                      icon: const Icon(
                                        Icons.remove_circle_outline,
                                      ),
                                      onPressed: () => setState(() {
                                        final v = e.value - 1;
                                        if (v <= 0) {
                                          _jumlah.remove(e.key);
                                        } else {
                                          _jumlah[e.key] = v;
                                        }
                                      }),
                                    ),
                                    Text(_angka(e.value), style: t.titleSmall),
                                    IconButton(
                                      tooltip: 'Tambah',
                                      icon: const Icon(
                                        Icons.add_circle_outline,
                                      ),
                                      onPressed: () => setState(
                                        () => _jumlah[e.key] = e.value + 1,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _simpan || _jumlah.isEmpty
                            ? null
                            : () => _kirim(stok),
                        child: Text(
                          widget.opname
                              ? 'Simpan hasil hitung'
                              : 'Simpan barang masuk',
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// Label QR tiap produk. Dicetak lewat PDF ke printer atau disimpan sebagai berkas.
class LabelPage extends ConsumerWidget {
  const LabelPage({super.key});

  Future<void> _cetak(List<Produk> produk) => Printing.layoutPdf(
    name: 'Label barang',
    onLayout: (format) async {
      final doc = pw.Document();
      doc.addPage(
        pw.MultiPage(
          pageFormat: format,
          build: (_) => [
            pw.Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final p in produk)
                  pw.Container(
                    width: 120,
                    padding: const pw.EdgeInsets.all(8),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(width: 0.5),
                    ),
                    child: pw.Column(
                      children: [
                        pw.BarcodeWidget(
                          barcode: pw.Barcode.qrCode(),
                          data: isiLabel(p),
                          width: 90,
                          height: 90,
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(p.nama, textAlign: pw.TextAlign.center),
                        pw.Text(p.kode, style: const pw.TextStyle(fontSize: 8)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
        ),
      );
      return doc.save();
    },
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(produkProvider);
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Label barang'),
        actions: [
          IconButton(
            tooltip: 'Cetak',
            icon: const Icon(Icons.print_outlined),
            onPressed: data.hasValue ? () => _cetak(data.value!) : null,
          ),
        ],
      ),
      body: data.when(
        loading: () => const RangkaDaftar(),
        error: (e, _) => StatusError(
          apa: 'produk',
          error: e,
          onCoba: () => ref.invalidate(produkProvider),
        ),
        data: (produk) => KolomTengah(
          child: GridView.count(
            padding: const EdgeInsets.all(16),
            crossAxisCount: 2,
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 0.85,
            children: [
              for (final p in produk)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        Expanded(
                          child: QrImageView(
                            data: isiLabel(p),
                            padding: EdgeInsets.zero,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          p.nama,
                          style: t.titleSmall,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(p.kode, style: t.bodySmall),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
