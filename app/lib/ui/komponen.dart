import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../models/models.dart';
import '../providers.dart';
import 'theme.dart';

/// Isi muncul dengan memudar dan naik sedikit. `urutan` menunda tiap item (maks 8 langkah)
/// supaya daftar terbuka berurutan, bukan sekaligus. Tanpa animasi bila pengguna mematikannya.
class Muncul extends StatelessWidget {
  const Muncul({super.key, required this.child, this.urutan = 0});
  final Widget child;
  final int urutan;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final tunda = (urutan < 8 ? urutan : 8) * 45;
    final total = 320 + tunda;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: total),
      curve: Interval(tunda / total, 1, curve: Curves.easeOutCubic),
      builder: (_, v, anak) => Opacity(
        opacity: v,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - v)),
          child: anak,
        ),
      ),
      child: child,
    );
  }
}

/// Umpan balik sentuhan untuk kartu yang bisa diketuk: naik 2 px dengan bayangan saat kursor
/// di atasnya, mengecil sedikit saat ditekan. Tidak ikut ambil bagian dalam arena gestur,
/// jadi ketukan tetap ditangani anaknya.
class Sentuh extends StatefulWidget {
  const Sentuh({super.key, required this.child, this.aktif = true});
  final Widget child;
  final bool aktif;

  @override
  State<Sentuh> createState() => _SentuhState();
}

class _SentuhState extends State<Sentuh> {
  bool _hover = false;
  bool _tekan = false;

  @override
  Widget build(BuildContext context) {
    if (!widget.aktif) return widget.child;
    final diam = MediaQuery.disableAnimationsOf(context);
    final dur = diam ? Duration.zero : const Duration(milliseconds: 160);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Listener(
        onPointerDown: (_) => setState(() => _tekan = true),
        onPointerUp: (_) => setState(() => _tekan = false),
        onPointerCancel: (_) => setState(() => _tekan = false),
        child: AnimatedScale(
          scale: _tekan ? 0.985 : 1,
          duration: dur,
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: dur,
            curve: Curves.easeOut,
            transform: Matrix4.translationValues(
              0,
              _hover && !_tekan ? -2 : 0,
              0,
            ),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: _hover
                  ? const [
                      BoxShadow(
                        color: Color(0x261B2A3A),
                        blurRadius: 18,
                        offset: Offset(0, 8),
                      ),
                    ]
                  : const [],
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// Pengganti `Card` untuk layar kerja: kartu yang sama, tetapi masuk dengan `Muncul` dan,
/// bila anaknya `InkWell` (kartu bisa diketuk), memberi umpan balik `Sentuh`.
class KartuHidup extends StatelessWidget {
  const KartuHidup({
    super.key,
    required this.child,
    this.margin,
    this.clipBehavior,
    this.urutan = 0,
  });
  final Widget child;
  final EdgeInsetsGeometry? margin;
  final Clip? clipBehavior;
  final int urutan;

  @override
  Widget build(BuildContext context) => Muncul(
    urutan: urutan,
    child: Sentuh(
      aktif: child is InkWell,
      child: Card(margin: margin, clipBehavior: clipBehavior, child: child),
    ),
  );
}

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
  const KolomTengah({super.key, required this.child, this.lebarMaks = 900});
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

/// Bilah aksi di bawah halaman: sejajar dengan kolom isi (640 px) di layar lebar supaya tombol
/// tidak terlempar ke tepi jendela; di ponsel memenuhi lebar seperti biasa.
class BarAksiBawah extends StatelessWidget {
  const BarAksiBawah({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: child,
        ),
      ),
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

/// Rangka daftar saat memuat: kedipan lembut supaya terasa sedang bekerja. Diam bila
/// pengguna mematikan animasi.
class RangkaDaftar extends StatefulWidget {
  const RangkaDaftar({super.key, this.baris = 6});
  final int baris;

  @override
  State<RangkaDaftar> createState() => _RangkaDaftarState();
}

class _RangkaDaftarState extends State<RangkaDaftar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _kedip = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _kedip.stop();
    } else if (!_kedip.isAnimating) {
      _kedip.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _kedip.dispose();
    super.dispose();
  }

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
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    );
    return Semantics(
      label: 'Memuat',
      child: FadeTransition(
        opacity: Tween<double>(
          begin: 0.45,
          end: 1,
        ).animate(CurvedAnimation(parent: _kedip, curve: Curves.easeInOut)),
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          children: [
            for (var i = 0; i < widget.baris; i++)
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
  const FilterCabang({super.key, this.inset = 16});

  /// Jarak kiri-kanan; 0 bila induknya sudah memberi padding sendiri.
  final double inset;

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
      padding: EdgeInsets.fromLTRB(inset, 8, inset, 4),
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

/// Lingkaran inisial berwarna: penanda cepat siapa atau apa baris ini.
class AvatarInisial extends StatelessWidget {
  const AvatarInisial({
    super.key,
    required this.nama,
    required this.warna,
    this.ikon,
    this.ukuran = 40,
  });
  final String nama;
  final Color warna;
  final IconData? ikon;
  final double ukuran;

  String get _inisial {
    final kata = nama
        .replaceAll(RegExp(r'\[[^\]]*\]'), '')
        .trim()
        .split(RegExp(r'\s+'))
        .where((k) => k.isNotEmpty)
        .toList();
    if (kata.isEmpty) return '?';
    final dua = kata.length > 1 ? kata[0][0] + kata[1][0] : kata[0][0];
    return dua.toUpperCase();
  }

  @override
  Widget build(BuildContext context) => Container(
    width: ukuran,
    height: ukuran,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: warna.withValues(alpha: 0.12),
      shape: BoxShape.circle,
    ),
    child: ikon != null
        ? Icon(ikon, size: ukuran * 0.5, color: warna)
        : Text(
            _inisial,
            style: TextStyle(
              color: warna,
              fontWeight: FontWeight.w700,
              fontSize: ukuran * 0.36,
            ),
          ),
  );
}

/// Satu baris daftar sebagai kartu sendiri: ruang bernapas antar baris dan tidak ada kartu
/// putih kosong yang memanjang di bawah isi.
class KartuBaris extends StatelessWidget {
  const KartuBaris({
    super.key,
    required this.leading,
    required this.judul,
    required this.sub,
    this.trailing,
    this.onTap,
  });
  final Widget leading;
  final String judul;
  final String sub;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Sentuh(
      aktif: onTap != null,
      child: Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        judul,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.titleSmall,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        sub,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall,
                      ),
                    ],
                  ),
                ),
                if (trailing != null) ...[const SizedBox(width: 8), trailing!],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Daftar kartu per baris, dengan ringkasan opsional di atas.
class DaftarKartu extends StatelessWidget {
  const DaftarKartu({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    this.header,
    this.footer,
  });
  final int itemCount;
  final Widget Function(BuildContext, int) itemBuilder;
  final Widget? header;
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final awal = header == null ? 0 : 1;
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: itemCount + awal + (footer == null ? 0 : 1),
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (c, i) {
        if (header != null && i == 0) return header!;
        if (i - awal >= itemCount) return footer!;
        return Muncul(urutan: i - awal, child: itemBuilder(c, i - awal));
      },
    );
  }
}

class Angka {
  const Angka(this.label, this.nilai, {this.warna});
  final String label;
  final String nilai;
  final Color? warna;
}

/// Tiga atau empat angka kunci dari daftar yang sedang tampil.
class StripAngka extends StatelessWidget {
  const StripAngka(this.angka, {super.key});
  final List<Angka> angka;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(
      children: [
        for (final (i, a) in angka.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Muncul(
              urutan: i,
              child: Card(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        a.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.bodySmall,
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          a.nilai,
                          style: t.titleLarge?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: a.warna,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
