import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../models/models.dart';
import '../providers.dart';
import 'theme.dart';

/// Titik berwarna + teks netral. Warna hanya di titik supaya teks selalu terbaca.
class LabelStatus extends StatelessWidget {
  const LabelStatus(this.label, this.warna, {super.key, this.tebal = false});
  final String label;
  final Color warna;
  final bool tebal;

  @override
  Widget build(BuildContext context) {
    final gaya = Theme.of(context).textTheme.bodyMedium;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: warna, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tebal ? gaya?.copyWith(fontWeight: FontWeight.w600) : gaya,
          ),
        ),
      ],
    );
  }
}

/// Daftar panjang: di layar lebar jadi kartu putih berradius 16 di atas latar halaman; di
/// ponsel memenuhi lebar (baris butuh seluruh lebar 360 px) di atas latar putih.
class KartuDaftar extends StatelessWidget {
  const KartuDaftar({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery.sizeOf(context).width < 600
      ? Material(color: Colors.white, child: child)
      : Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: Card(clipBehavior: Clip.antiAlias, child: child),
        );
}

/// Membatasi lebar isi di layar lebar; di ponsel tidak berpengaruh.
class KolomTengah extends StatelessWidget {
  const KolomTengah({super.key, required this.child, this.lebarMaks = 720});
  final Widget child;
  final double lebarMaks;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: lebarMaks),
      child: child,
    ),
  );
}

/// Keadaan kosong: sebut penyebabnya, beri satu tindakan bila ada.
class StatusKosong extends StatelessWidget {
  const StatusKosong({
    super.key,
    required this.judul,
    required this.pesan,
    this.aksi,
    this.onAksi,
    this.ikon = Icons.inbox_outlined,
  });
  final IconData ikon;
  final String judul;
  final String pesan;
  final String? aksi;
  final VoidCallback? onAksi;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: const BoxDecoration(
                color: merekMuda,
                shape: BoxShape.circle,
              ),
              child: Icon(ikon, color: merek, size: 26),
            ),
            const SizedBox(height: 14),
            Text(judul, style: t.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(
              pesan,
              style: t.bodyMedium?.copyWith(color: warnaTeksSekunder(context)),
              textAlign: TextAlign.center,
            ),
            if (aksi != null && onAksi != null) ...[
              const SizedBox(height: 16),
              OutlinedButton(onPressed: onAksi, child: Text(aksi!)),
            ],
          ],
        ),
      ),
    );
  }
}

Color warnaTeksSekunder(BuildContext context) =>
    Theme.of(context).colorScheme.onSurfaceVariant;

/// Keadaan gagal: kalimat biasa, tombol coba lagi, rincian teknis disembunyikan.
class StatusError extends StatefulWidget {
  const StatusError({
    super.key,
    required this.apa,
    required this.error,
    required this.onCoba,
  });
  final String apa;
  final Object error;
  final VoidCallback onCoba;

  @override
  State<StatusError> createState() => _StatusErrorState();
}

class _StatusErrorState extends State<StatusError> {
  bool _rinci = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Gagal memuat ${widget.apa}',
              style: t.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Periksa koneksi internet, lalu coba lagi.',
              style: t.bodyMedium?.copyWith(color: warnaTeksSekunder(context)),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            OutlinedButton(
              onPressed: widget.onCoba,
              child: const Text('Coba lagi'),
            ),
            TextButton(
              onPressed: () => setState(() => _rinci = !_rinci),
              child: Text(_rinci ? 'Sembunyikan rincian' : 'Lihat rincian'),
            ),
            if (_rinci)
              SelectableText(
                widget.error.toString(),
                style: t.bodySmall,
                textAlign: TextAlign.center,
              ),
          ],
        ),
      ),
    );
  }
}

/// Rangka daftar saat memuat: diam, tanpa animasi.
class RangkaDaftar extends StatelessWidget {
  const RangkaDaftar({super.key, this.baris = 6});
  final int baris;

  @override
  Widget build(BuildContext context) {
    final warna = Theme.of(context).colorScheme.surfaceContainerHigh;
    Widget bar(double lebar, double tinggi) => FractionallySizedBox(
      widthFactor: lebar,
      alignment: Alignment.centerLeft,
      child: Container(
        height: tinggi,
        decoration: BoxDecoration(
          color: warna,
          borderRadius: BorderRadius.circular(4),
        ),
      ),
    );
    return Semantics(
      label: 'Memuat',
      child: ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          for (var i = 0; i < baris; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                children: [
                  bar(0.55, 14),
                  const SizedBox(height: 8),
                  bar(0.8, 12),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Penanda selama data uji coba (dummy) masih ikut terhitung di angka ringkasan.
class CatatanDataUji extends StatelessWidget {
  const CatatanDataUji({super.key});

  @override
  Widget build(BuildContext context) => AppConfig.dataUji
      ? Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Align(
            alignment: Alignment.centerLeft,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xFFFFF4DB),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                child: Text(
                  'Data uji coba: angka masih memuat data dummy.',
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: warnaPerhatian),
                ),
              ),
            ),
          ),
        )
      : const SizedBox.shrink();
}

/// Dialog satu isian teks. Controller dimiliki State supaya baru dibuang setelah
/// animasi tutup selesai.
class DialogTeks extends StatefulWidget {
  const DialogTeks({
    super.key,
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
  State<DialogTeks> createState() => _DialogTeksState();
}

class _DialogTeksState extends State<DialogTeks> {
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

/// Pilih kantor untuk Owner dan RM: menyaring Beranda, Customer, Pesanan, dan Analisa. Tidak
/// tampil bila hanya ada satu kantor atau untuk peran yang terikat satu cabang.
class FilterCabang extends ConsumerWidget {
  const FilterCabang({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final role = ref.watch(sessionProvider).value?.role;
    if (role != UserRole.owner && role != UserRole.regionalManager) {
      return const SizedBox.shrink();
    }
    final cabang = ref.watch(cabangProvider).value ?? const <Cabang>[];
    if (cabang.length < 2) return const SizedBox.shrink();
    final pilih = ref.watch(cabangFilterProvider);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ChoiceChip(
              label: const Text('Semua kantor'),
              selected: pilih == null,
              onSelected: (_) =>
                  ref.read(cabangFilterProvider.notifier).pilih(null),
            ),
          ),
          for (final c in cabang)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Tooltip(
                message: c.provinsi ?? c.nama,
                child: ChoiceChip(
                  label: Text(c.nama),
                  selected: pilih == c.id,
                  onSelected: (_) =>
                      ref.read(cabangFilterProvider.notifier).pilih(c.id),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
