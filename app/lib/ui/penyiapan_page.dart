import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../models/models.dart';
import '../providers.dart';
import 'komponen.dart';
import 'stok_page.dart' show ScanStokPage;
import 'theme.dart';

String _jumlah(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

/// Hasil dialog pencocokan: kode produk dan jumlah yang diketik inventory.
typedef _Cocok = ({String kode, double qty});

/// Inventory menyiapkan satu pesanan yang sudah disetujui penuh: tiap barang dicocokkan
/// dengan scan QR rak (jenis) dan jumlah yang diketik, lalu dikonfirmasi siap angkut.
/// Stok gudang berkurang saat konfirmasi.
class PenyiapanPage extends ConsumerWidget {
  const PenyiapanPage({super.key, required this.id});
  final String id;

  Future<void> _jalankan(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() kerja,
    String sukses,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await kerja();
      ref
        ..invalidate(pesananProvider)
        ..invalidate(stokProvider);
      messenger.showSnackBar(SnackBar(content: Text(sukses)));
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  Future<void> _cocokkan(
    BuildContext context,
    WidgetRef ref,
    PesananItem item,
  ) async {
    final hasil = await showDialog<_Cocok>(
      context: context,
      builder: (_) => _DialogCocokkan(item: item),
    );
    if (hasil == null || !context.mounted) return;
    await _jalankan(
      context,
      ref,
      () => ref
          .read(repositoryProvider)
          .siapkanItem(item.id, hasil.kode, hasil.qty),
      '${item.produkNama} cocok.',
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = ref
        .watch(pesananProvider)
        .value
        ?.where((o) => o.id == id)
        .firstOrNull;
    final t = Theme.of(context).textTheme;
    if (p == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Siapkan barang')),
        body: const StatusKosong(
          judul: 'Pesanan tidak ditemukan',
          pesan: 'Mungkin sudah tidak bisa Anda lihat.',
        ),
      );
    }
    final cocok = p.items.where((i) => i.qtySiap != null).length;
    final lengkap = p.items.isNotEmpty && cocok == p.items.length;
    final repo = ref.read(repositoryProvider);
    return Scaffold(
      appBar: AppBar(title: Text('Siapkan ${p.kode ?? 'pesanan'}')),
      body: KolomTengah(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Text(p.customerNama, style: t.titleMedium),
            const SizedBox(height: 4),
            Text(
              p.siap
                  ? 'Sudah dikonfirmasi siap angkut. Stok gudang sudah berkurang.'
                  : '$cocok dari ${p.items.length} barang dicocokkan. Scan QR di rak, lalu ketik jumlahnya.',
              style: t.bodySmall,
            ),
            const SizedBox(height: 8),
            for (final i in p.items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  i.qtySiap != null
                      ? Icons.check_circle
                      : Icons.radio_button_unchecked,
                  color: i.qtySiap != null ? warnaBaik : warnaNetral,
                ),
                title: Text(i.produkNama),
                subtitle: Text(
                  i.qtySiap != null
                      ? '${_jumlah(i.qty)} ${i.satuan} · cocok'
                      : '${_jumlah(i.qty)} ${i.satuan}',
                ),
                trailing: p.siap
                    ? null
                    : OutlinedButton(
                        onPressed: () => _cocokkan(context, ref, i),
                        child: Text(i.qtySiap != null ? 'Ulangi' : 'Cocokkan'),
                      ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: p.siap
              ? OutlinedButton(
                  onPressed: () async {
                    final alasan = await showDialog<String>(
                      context: context,
                      builder: (_) => const DialogTeks(
                        judul: 'Batalkan siap angkut',
                        label: 'Alasan (mis. barang rusak)',
                        aksi: 'Batalkan',
                      ),
                    );
                    if (alasan == null || !context.mounted) return;
                    await _jalankan(
                      context,
                      ref,
                      () => repo.batalkanSiap(p.id, alasan),
                      'Dibatalkan. Stok kembali, pesanan perlu disiapkan lagi.',
                    );
                  },
                  child: const Text('Batalkan siap angkut'),
                )
              : FilledButton(
                  onPressed: lengkap
                      ? () => _jalankan(
                          context,
                          ref,
                          () => repo.konfirmasiSiap(p.id),
                          'Siap angkut. Stok berkurang.',
                        )
                      : null,
                  child: const Text('Konfirmasi siap angkut'),
                ),
        ),
      ),
    );
  }
}

/// Kode dari QR rak ("UTM|KODE") atau yang diketik langsung.
String _kodeRak(String raw) =>
    (kodeDariLabel(raw.trim()) ?? raw.trim()).toUpperCase();

class _DialogCocokkan extends StatefulWidget {
  const _DialogCocokkan({required this.item});
  final PesananItem item;

  @override
  State<_DialogCocokkan> createState() => _DialogCocokkanState();
}

class _DialogCocokkanState extends State<_DialogCocokkan> {
  final _kode = TextEditingController();
  final _qty = TextEditingController();

  @override
  void dispose() {
    _kode.dispose();
    _qty.dispose();
    super.dispose();
  }

  double? get _angka => double.tryParse(_qty.text.trim().replaceAll(',', '.'));

  bool get _siap => _kode.text.trim().isNotEmpty && (_angka ?? 0) > 0;

  Future<void> _scan() async {
    final raw = await Navigator.of(context)
        .push<String>(MaterialPageRoute(builder: (_) => const ScanKodePage()));
    if (raw != null) setState(() => _kode.text = _kodeRak(raw));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.item.produkNama),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _kode,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            labelText: 'Kode produk di rak',
            suffixIcon: ScanStokPage.pakaiKamera
                ? IconButton(
                    tooltip: 'Scan QR rak',
                    icon: const Icon(Icons.qr_code_scanner),
                    onPressed: _scan,
                  )
                : null,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _qty,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Jumlah (${widget.item.satuan})',
          ),
          onChanged: (_) => setState(() {}),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: _siap
            ? () =>
                  Navigator.of(context)
                      .pop((kode: _kodeRak(_kode.text), qty: _angka!))
            : null,
        child: const Text('Simpan'),
      ),
    ],
  );
}

/// Pemindai satu kali: mengembalikan isi QR pertama yang terbaca.
class ScanKodePage extends StatefulWidget {
  const ScanKodePage({super.key});

  @override
  State<ScanKodePage> createState() => _ScanKodePageState();
}

class _ScanKodePageState extends State<ScanKodePage> {
  bool _selesai = false;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scan QR rak')),
    body: MobileScanner(
      onDetect: (cap) {
        if (_selesai) return;
        for (final b in cap.barcodes) {
          final v = b.rawValue;
          if (v != null) {
            _selesai = true;
            Navigator.of(context).pop(v);
            return;
          }
        }
      },
      errorBuilder: (context, error) => const Center(
        child: Text('Kamera tidak tersedia. Ketik kode produk.'),
      ),
    ),
  );
}
