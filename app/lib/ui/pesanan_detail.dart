import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';
import 'penyiapan_page.dart';
import 'pesanan_form.dart';
import 'theme.dart';

String _jumlah(double v) =>
    v == v.roundToDouble() ? v.toInt().toString() : v.toString();

class PesananDetail extends ConsumerWidget {
  const PesananDetail({super.key, required this.id});
  final String id;

  Future<bool> _konfirmasi(
    BuildContext context,
    String judul,
    String isi,
    String aksi,
  ) async {
    final ya = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(judul),
        content: Text(isi),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(aksi),
          ),
        ],
      ),
    );
    return ya ?? false;
  }

  Future<void> _jalankan(
    BuildContext context,
    WidgetRef ref,
    Future<void> Function() kerja,
    String sukses, {
    bool tutup = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      await kerja();
      ref.invalidate(pesananProvider);
      ref.invalidate(stokProvider);
      ref.invalidate(pengirimanProvider);
      // Omzet masuk ke omzet, jadi hasil analisa ikut berubah.
      ref.invalidate(analisaProvider);
      ref.invalidate(salesStatProvider);
      messenger.showSnackBar(SnackBar(content: Text(sukses)));
      if (tutup) nav.pop();
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(sessionProvider).value;
    final p = ref
        .watch(pesananProvider)
        .value
        ?.where((o) => o.id == id)
        .firstOrNull;
    final repo = ref.read(repositoryProvider);
    final t = Theme.of(context).textTheme;

    if (p == null || profile == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pesanan')),
        body: const Center(child: Text('Pesanan tidak ditemukan.')),
      );
    }

    final milikSendiri =
        profile.role == UserRole.sales && profile.id == p.salesId;
    final giliran = p.giliranSetuju;
    final bisaMenyetujui = giliran != null && profile.role == giliran;
    final lanjutKe = switch (p.tahapSetuju) {
      0 => 'RM',
      1 => 'Owner',
      _ => null,
    };
    final bisaAjukanBatal =
        p.status == PesananStatus.disetujui &&
        !p.terkirim &&
        p.pembatalan == null &&
        (milikSendiri ||
            profile.role == UserRole.supervisor ||
            profile.role == UserRole.branchManager);
    final bisaPutusBatal =
        p.pembatalan != null &&
        p.pembatalan!.diajukanOleh != profile.id &&
        (profile.role == UserRole.owner || profile.role == p.giliranPutusBatal);
    final aksi = <Widget>[
      if (milikSendiri && p.status.bisaDiedit)
        OutlinedButton(
          onPressed: () => Navigator.of(
            context,
          ).push<bool>(MaterialPageRoute(builder: (_) => PesananForm(edit: p))),
          child: const Text('Ubah'),
        ),
      if (milikSendiri &&
          p.status == PesananStatus.diajukan &&
          p.tahapSetuju == 0)
        OutlinedButton(
          onPressed: () async {
            final alasan = await showDialog<String>(
              context: context,
              builder: (_) => DialogTeks(
                judul: 'Batalkan pesanan ${p.customerNama}?',
                label: 'Alasan pembatalan',
                aksi: 'Batalkan pesanan',
              ),
            );
            if (alasan == null || !context.mounted) return;
            await _jalankan(
              context,
              ref,
              () => repo.batalkanPesanan(p.id, alasan),
              'Pesanan dibatalkan.',
            );
          },
          child: const Text('Batalkan'),
        ),
      if (milikSendiri && p.status == PesananStatus.draft)
        FilledButton(
          onPressed: () => _jalankan(
            context,
            ref,
            () => repo.ubahStatusPesanan(p.id, PesananStatus.diajukan),
            'Pesanan diajukan.',
          ),
          child: const Text('Ajukan'),
        ),
      if (bisaMenyetujui)
        OutlinedButton(
          onPressed: () async {
            final alasan = await showDialog<String>(
              context: context,
              builder: (_) => DialogTeks(
                judul: 'Tolak pesanan ${p.customerNama}?',
                label: 'Alasan penolakan',
                aksi: 'Tolak',
              ),
            );
            if (alasan == null || !context.mounted) return;
            await _jalankan(
              context,
              ref,
              () => repo.setujuiPesanan(p.id, setuju: false, catatan: alasan),
              'Pesanan ditolak.',
            );
          },
          child: const Text('Tolak'),
        ),
      if (bisaMenyetujui)
        FilledButton(
          onPressed: () async {
            if (await _konfirmasi(
                  context,
                  'Setujui pesanan?',
                  lanjutKe != null
                      ? '${rupiahPenuh(p.total)} untuk ${p.customerNama} diteruskan ke $lanjutKe. Pesanan tidak bisa diubah lagi.'
                      : '${rupiahPenuh(p.total)} untuk ${p.customerNama} diteruskan ke inventory untuk disiapkan. Dihitung sebagai omzet setelah barang terkirim.',
                  'Setujui',
                ) &&
                context.mounted) {
              await _jalankan(
                context,
                ref,
                () => repo.setujuiPesanan(p.id, setuju: true),
                lanjutKe != null
                    ? 'Disetujui, menunggu $lanjutKe.'
                    : 'Pesanan disetujui penuh.',
              );
            }
          },
          child: const Text('Setujui'),
        ),
      if (bisaAjukanBatal)
        OutlinedButton(
          onPressed: () async {
            final alasan = await showDialog<String>(
              context: context,
              builder: (_) => DialogTeks(
                judul: 'Ajukan pembatalan?',
                label: 'Alasan pembatalan',
                aksi: 'Ajukan',
              ),
            );
            if (alasan == null || !context.mounted) return;
            await _jalankan(
              context,
              ref,
              () => repo.ajukanPembatalan(p.id, alasan),
              'Pembatalan diajukan, menunggu keputusan atasan.',
            );
          },
          child: const Text('Ajukan pembatalan'),
        ),
      if (bisaPutusBatal) ...[
        OutlinedButton(
          onPressed: () async {
            final alasan = await showDialog<String>(
              context: context,
              builder: (_) => DialogTeks(
                judul: 'Tolak pembatalan?',
                label: 'Alasan penolakan',
                aksi: 'Tolak',
              ),
            );
            if (alasan == null || !context.mounted) return;
            await _jalankan(
              context,
              ref,
              () =>
                  repo.putuskanPembatalan(p.id, setuju: false, catatan: alasan),
              'Pembatalan ditolak, pesanan tetap berjalan.',
            );
          },
          child: const Text('Tolak'),
        ),
        FilledButton(
          onPressed: () async {
            if (!await _konfirmasi(
                  context,
                  'Setujui pembatalan?',
                  'Pesanan untuk ${p.customerNama} dibatalkan. Barang yang sudah '
                      'disiapkan kembali ke stok. Tidak bisa dibatalkan lagi.',
                  'Batalkan pesanan',
                ) ||
                !context.mounted) {
              return;
            }
            await _jalankan(
              context,
              ref,
              () => repo.putuskanPembatalan(p.id, setuju: true),
              'Pesanan dibatalkan.',
            );
          },
          child: const Text('Setujui pembatalan'),
        ),
      ],
      if (p.status == PesananStatus.disetujui && profile.role.bisaSiapkan)
        FilledButton(
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(builder: (_) => PenyiapanPage(id: p.id)),
          ),
          child: Text(p.siap ? 'Penyiapan' : 'Siapkan barang'),
        ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pesanan'),
        actions: [
          if (milikSendiri && p.status == PesananStatus.draft)
            IconButton(
              tooltip: 'Hapus draft',
              icon: Icon(
                Icons.delete_outline,
                color: Theme.of(context).colorScheme.error,
              ),
              onPressed: () async {
                if (await _konfirmasi(
                      context,
                      'Hapus draft?',
                      'Draft untuk ${p.customerNama} akan dihapus.',
                      'Hapus',
                    ) &&
                    context.mounted) {
                  await _jalankan(
                    context,
                    ref,
                    () => repo.hapusPesanan(p.id),
                    'Draft dihapus.',
                    tutup: true,
                  );
                }
              },
            ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Text(p.customerNama, style: t.titleLarge),
              const SizedBox(height: 4),
              Wrap(
                spacing: 8,
                runSpacing: 2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  LabelStatus(
                    p.labelStatus,
                    warnaPesanan(p.status),
                    tebal: true,
                  ),
                  Text(
                    [
                      tanggalPendek(p.tanggal),
                      if (!milikSendiri && p.salesNama != null)
                        'Sales ${p.salesNama}',
                    ].join(' · '),
                    style: t.bodyMedium?.copyWith(
                      color: warnaTeksSekunder(context),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              for (final i in p.items)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(i.produkNama),
                  subtitle: Text(
                    '${_jumlah(i.qty)} ${i.satuan} × ${rupiahPenuh(i.harga)}',
                  ),
                  trailing: Text(rupiahPenuh(i.subtotal)),
                ),
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(
                  children: [
                    Expanded(child: Text('Total', style: t.titleMedium)),
                    Text(rupiahPenuh(p.total), style: t.titleMedium),
                  ],
                ),
              ),
              _RiwayatPersetujuan(
                id: p.id,
                tahap: p.tahapSetuju,
                status: p.status,
              ),
              if (p.pembatalan != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Pembatalan diajukan oleh ${p.pembatalan!.nama ?? p.pembatalan!.peran.label} '
                    '(${tanggalPendek(p.pembatalan!.waktu)}), menunggu '
                    '${p.giliranPutusBatal == UserRole.regionalManager ? 'RM' : 'BM'}. '
                    'Alasan: ${p.pembatalan!.alasan}',
                    style: t.bodyMedium,
                  ),
                ),
              if (p.status == PesananStatus.dibatalkan && p.alasanBatal != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Dibatalkan. Alasan: ${p.alasanBatal}',
                    style: t.bodyMedium,
                  ),
                ),
              if (p.status == PesananStatus.disetujui && !p.siap)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Menunggu inventory menyiapkan barang. Kode QR pesanan muncul setelah siap angkut.',
                    style: t.bodySmall,
                  ),
                ),
              if (p.status == PesananStatus.disetujui &&
                  p.siap &&
                  p.kode != null)
                _KodePesanan(kode: p.kode!, customer: p.customerNama),
              if (p.catatan != null && p.catatan!.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('Catatan', style: t.labelMedium),
                Text(p.catatan!),
              ],
            ],
          ),
        ),
      ),
      bottomNavigationBar: aksi.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    for (var i = 0; i < aksi.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      aksi[i],
                    ],
                  ],
                ),
              ),
            ),
    );
  }
}

/// Siapa yang sudah memutuskan, kapan, dan alasan bila ditolak.
class _RiwayatPersetujuan extends ConsumerWidget {
  const _RiwayatPersetujuan({
    required this.id,
    required this.tahap,
    required this.status,
  });
  final String id;
  final int tahap;
  final PesananStatus status;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Tahap dan status ikut kunci supaya keputusan baru langsung dimuat ulang.
    final riwayat =
        ref.watch(riwayatPersetujuanProvider((id, tahap, status))).value ??
        const <Persetujuan>[];
    if (riwayat.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Riwayat persetujuan', style: t.labelMedium),
          const SizedBox(height: 4),
          for (final r in riwayat)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                [
                  '${r.peran}${r.nama != null ? ' (${r.nama})' : ''} '
                      '${r.setuju ? 'menyetujui' : 'menolak'}',
                  tanggalPendek(r.waktu),
                  if (r.catatan != null) 'alasan: ${r.catatan}',
                ].join(' · '),
                style: t.bodyMedium,
              ),
            ),
        ],
      ),
    );
  }
}

/// QR dan kode pendek yang dicocokkan kurir saat mengambil barang di gudang.
class _KodePesanan extends StatelessWidget {
  const _KodePesanan({required this.kode, required this.customer});
  final String kode;
  final String customer;

  Future<void> _cetak() => Printing.layoutPdf(
    name: 'Label $kode',
    onLayout: (format) async {
      final doc = pw.Document();
      doc.addPage(
        pw.Page(
          pageFormat: format,
          build: (_) => pw.Align(
            alignment: pw.Alignment.topLeft,
            child: pw.Container(
              width: 180,
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(border: pw.Border.all(width: 0.5)),
              child: pw.Column(
                children: [
                  pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: isiLabelPesanan(kode),
                    width: 140,
                    height: 140,
                  ),
                  pw.SizedBox(height: 6),
                  pw.Text(
                    kode,
                    style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                    ),
                  ),
                  pw.Text(customer, textAlign: pw.TextAlign.center),
                ],
              ),
            ),
          ),
        ),
      );
      return doc.save();
    },
  );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          QrImageView(
            data: isiLabelPesanan(kode),
            size: 120,
            padding: EdgeInsets.zero,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Kode pesanan', style: t.labelMedium),
                SelectableText(kode, style: t.titleLarge),
                const SizedBox(height: 4),
                Text(
                  'Kurir memindai atau mengetik kode ini, lalu mencentang barang yang dimuat.',
                  style: t.bodySmall,
                ),
                TextButton.icon(
                  onPressed: _cetak,
                  icon: const Icon(Icons.print_outlined),
                  label: const Text('Cetak label'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
