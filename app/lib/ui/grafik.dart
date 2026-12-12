import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';

import '../models/ringkasan.dart';
import 'format.dart';
import 'komponen.dart' show Muncul, Sentuh;
import 'theme.dart';

/// Warna grafik: satu rona abu-biru yang menggelap mengikuti nilai atau tahap. Merah merek
/// tetap khusus untuk aksi dan hal buruk, jadi tidak dipakai untuk data.
const warnaGrafikTerang = Color(0xFF9AA5B1);
const warnaGrafikPilih = Color(0xFF2B3640);

/// Permukaan kartu grafik yang sama untuk semua grafik di Beranda.
class KartuGrafik extends StatelessWidget {
  const KartuGrafik({
    super.key,
    required this.judul,
    required this.child,
    this.keterangan,
    this.onTap,
    this.urutan = 0,
  });
  final int urutan;
  final String judul;
  final String? keterangan;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Muncul(
      urutan: urutan,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: onTap,
                child: Row(
                  children: [
                    Expanded(child: Text(judul, style: t.titleMedium)),
                    if (onTap != null)
                      const Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: warnaNetral,
                      ),
                  ],
                ),
              ),
              if (keterangan != null) ...[
                const SizedBox(height: 2),
                Text(keterangan!, style: t.bodySmall),
              ],
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

/// Angka utama dengan perubahan dan, bila ada, garis tren kecil di sampingnya.
class KartuAngka extends StatelessWidget {
  const KartuAngka({
    super.key,
    required this.label,
    required this.nilai,
    this.keterangan,
    this.perubahan,
    this.garis,
    this.onTap,
    this.utama = false,
    this.urutan = 0,
  });
  final int urutan;
  final String label;
  final String nilai;

  /// Angka terpenting layar: kartu gelap dengan angka putih besar.
  final bool utama;
  final String? keterangan;

  /// Persen perubahan; null berarti tidak ada pembanding dan chip tidak ditampilkan.
  final double? perubahan;
  final List<double>? garis;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final naik = (perubahan ?? 0) >= 0;
    final warna = utama
        ? (naik ? const Color(0xFF7FD48A) : const Color(0xFFFF9B9B))
        : (naik ? warnaBaik : warnaBuruk);
    final teksNilai = utama ? Colors.white : null;
    final teksKecil = t.bodySmall?.copyWith(
      color: utama ? const Color(0xFFB9BEC6) : null,
    );
    final kartu = Card(
      color: utama ? permukaanGelap : null,
      shape: utama
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))
          : null,
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: utama
            ? BoxDecoration(
                // Satu-satunya gradien: menandai angka terpenting layar, dari gelap ke
                // sentuhan warna merek di sudut kanan atas.
                gradient: LinearGradient(
                  begin: Alignment.topRight,
                  end: Alignment.bottomLeft,
                  colors: [
                    Color.alphaBlend(
                      merek.withValues(alpha: 0.38),
                      permukaanGelap,
                    ),
                    permukaanGelap,
                  ],
                  stops: const [0, 0.65],
                ),
              )
            : null,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: teksKecil),
                SizedBox(height: utama ? 8 : 4),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          nilai,
                          style: t.headlineSmall?.copyWith(
                            fontSize: utama ? 34 : 28,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                            color: teksNilai,
                          ),
                        ),
                      ),
                    ),
                    if (garis != null && garis!.length > 1)
                      Padding(
                        padding: const EdgeInsets.only(left: 8, bottom: 4),
                        child: SizedBox(
                          width: 72,
                          height: 28,
                          child: ExcludeSemantics(
                            child: CustomPaint(
                              painter: _GarisKecil(garis!, terang: utama),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                if (perubahan != null) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Icon(
                        naik ? Icons.arrow_upward : Icons.arrow_downward,
                        size: 14,
                        color: warna,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          '${persen(perubahan!.abs())} dari periode sama bulan lalu',
                          style: teksKecil?.copyWith(color: warna),
                        ),
                      ),
                    ],
                  ),
                ],
                if (keterangan != null) ...[
                  const SizedBox(height: 4),
                  Text(keterangan!, style: teksKecil),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    return Muncul(
      urutan: urutan,
      child: Sentuh(aktif: onTap != null, child: kartu),
    );
  }
}

class _GarisKecil extends CustomPainter {
  _GarisKecil(this.nilai, {this.terang = false});
  final List<double> nilai;
  final bool terang;

  @override
  void paint(Canvas canvas, Size size) {
    final maks = nilai.reduce((a, b) => a > b ? a : b);
    final rentang = maks <= 0 ? 1.0 : maks;
    Offset titik(int i) => Offset(
      size.width * i / (nilai.length - 1),
      size.height - 3 - (size.height - 6) * nilai[i] / rentang,
    );
    final jalur = Path()..moveTo(titik(0).dx, titik(0).dy);
    for (var i = 1; i < nilai.length; i++) {
      jalur.lineTo(titik(i).dx, titik(i).dy);
    }
    canvas
      ..drawPath(
        jalur,
        Paint()
          ..color = terang ? Colors.white : warnaGrafikTerang
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      )
      ..drawCircle(titik(nilai.length - 1), 3.5, Paint()..color = Colors.white)
      ..drawCircle(
        titik(nilai.length - 1),
        2.5,
        Paint()..color = terang ? merek : warnaGrafikPilih,
      );
  }

  @override
  bool shouldRepaint(_GarisKecil o) => o.nilai != nilai || o.terang != terang;
}

/// Batang omzet per bulan. Sentuh atau arahkan kursor ke satu bulan untuk melihat nilainya
/// dan selisihnya dari bulan sebelumnya; angka yang sama juga tertulis di atas grafik, jadi
/// tidak ada nilai yang hanya muncul lewat sorotan.
class GrafikTren extends StatefulWidget {
  const GrafikTren({super.key, required this.tren, this.tinggi = 180});
  final List<OmzetBulan> tren;
  final double tinggi;

  @override
  State<GrafikTren> createState() => _GrafikTrenState();
}

class _GrafikTrenState extends State<GrafikTren> {
  int? _pilih;

  static double _batasAtas(double maks) {
    if (maks <= 0) return 1;
    var skala = 1.0;
    while (maks / skala >= 10) {
      skala *= 10;
    }
    for (final k in const [1.0, 2.0, 2.5, 5.0, 10.0]) {
      if (maks <= k * skala) return k * skala;
    }
    return 10 * skala;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final data = widget.tren;
    final maks = data.fold<double>(0, (a, b) => a > b.omzet ? a : b.omzet);
    if (maks == 0) {
      return Text(
        'Belum ada pesanan terkirim dalam ${data.length} bulan terakhir.',
        style: t.bodySmall,
      );
    }
    final i = (_pilih ?? data.length - 1).clamp(0, data.length - 1);
    final sekarang = data[i];
    final lalu = i > 0 ? data[i - 1].omzet : null;
    final selisih = lalu == null || lalu == 0
        ? null
        : (sekarang.omzet - lalu) / lalu * 100;
    final bulan = DateFormat('MMMM y', 'id_ID');
    final batas = _batasAtas(maks);
    final ringkas = [
      for (final o in data)
        '${DateFormat('MMM', 'id_ID').format(o.bulan)} ${rupiah(o.omzet)}',
    ].join(', ');
    return Semantics(
      label: 'Omzet terkirim per bulan: $ringkas',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ExcludeSemantics(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 8,
              children: [
                Text(
                  rupiah(sekarang.omzet),
                  style: t.titleLarge?.copyWith(
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    [
                      bulan.format(sekarang.bulan),
                      if (selisih != null)
                        '${selisih >= 0 ? 'naik' : 'turun'} ${persen(selisih.abs())} dari bulan sebelumnya'
                      else if (lalu == 0)
                        'bulan sebelumnya tanpa omzet',
                    ].join(' · '),
                    style: t.bodySmall,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          ExcludeSemantics(
            child: SizedBox(
              height: widget.tinggi,
              child: LayoutBuilder(
                builder: (context, c) {
                  int indeks(double x) =>
                      ((x - _LukisTren.kiri) /
                              (c.maxWidth - _LukisTren.kiri) *
                              data.length)
                          .floor()
                          .clamp(0, data.length - 1);
                  return MouseRegion(
                    onHover: (e) =>
                        setState(() => _pilih = indeks(e.localPosition.dx)),
                    onExit: (_) => setState(() => _pilih = null),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapDown: (d) =>
                          setState(() => _pilih = indeks(d.localPosition.dx)),
                      onHorizontalDragUpdate: (d) =>
                          setState(() => _pilih = indeks(d.localPosition.dx)),
                      child: CustomPaint(
                        size: Size(c.maxWidth, widget.tinggi),
                        painter: _LukisTren(
                          data: data,
                          batas: batas,
                          pilih: i,
                          teks: t.bodySmall!,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LukisTren extends CustomPainter {
  _LukisTren({
    required this.data,
    required this.batas,
    required this.pilih,
    required this.teks,
  });
  final List<OmzetBulan> data;
  final double batas;
  final int pilih;
  final TextStyle teks;

  static const kiri = 44.0;
  static const _bawah = 22.0;

  void _tulis(
    Canvas canvas,
    String s,
    Offset pos, {
    bool tengah = false,
    bool kanan = false,
    Color? warna,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: teks.copyWith(fontSize: 11, color: warna ?? warnaNetral),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = tengah
        ? pos.dx - tp.width / 2
        : kanan
        ? pos.dx - tp.width
        : pos.dx;
    tp.paint(canvas, Offset(dx, pos.dy - tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final tinggiPlot = size.height - _bawah;
    final lebarPlot = size.width - kiri;
    final garis = Paint()
      ..color = const Color(0xFFE6E8EA)
      ..strokeWidth = 1;
    for (final f in const [0.0, 0.5, 1.0]) {
      final y = tinggiPlot - tinggiPlot * f;
      canvas.drawLine(Offset(kiri, y), Offset(size.width, y), garis);
      _tulis(canvas, rupiah(batas * f), Offset(kiri - 6, y), kanan: true);
    }
    final lebarSlot = lebarPlot / data.length;
    final lebarBatang = (lebarSlot - 6).clamp(6.0, 36.0);
    final bulan = DateFormat('MMM', 'id_ID');
    final rapat = lebarSlot < 28;
    for (var i = 0; i < data.length; i++) {
      final xTengah = kiri + lebarSlot * (i + 0.5);
      final tinggi = tinggiPlot * (data[i].omzet / batas);
      final aktif = i == pilih;
      if (aktif) {
        canvas.drawRect(
          Rect.fromLTWH(kiri + lebarSlot * i, 0, lebarSlot, tinggiPlot),
          Paint()..color = const Color(0xFFF1F3F4),
        );
      }
      final h = data[i].omzet == 0 ? 2.0 : tinggi;
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(
            xTengah - lebarBatang / 2,
            tinggiPlot - h,
            lebarBatang,
            h,
          ),
          topLeft: const Radius.circular(4),
          topRight: const Radius.circular(4),
        ),
        Paint()..color = aktif ? warnaGrafikPilih : warnaGrafikTerang,
      );
      if (!rapat || i.isEven || aktif) {
        _tulis(
          canvas,
          bulan.format(data[i].bulan),
          Offset(xTengah, size.height - _bawah / 2 + 2),
          tengah: true,
          warna: aktif ? teksUtama : warnaNetral,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_LukisTren o) =>
      o.pilih != pilih || o.data != data || o.batas != batas;
}

/// Satu tahap pada [DiagramAlur].
class TahapAlur {
  const TahapAlur({
    required this.label,
    required this.jumlah,
    required this.onTap,
    this.catatan,
    this.warna,
  });
  final String label;
  final int jumlah;

  /// Warna batang bila tahap punya makna sendiri (mis. status retensi); bila kosong mengikuti ramp.
  final Color? warna;
  final String? catatan;
  final VoidCallback onTap;
}

/// Pesanan menurut tahapnya, dari menunggu keputusan sampai terkirim. Panjang batang
/// sebanding dengan jumlah; makin jauh tahapnya makin gelap. Jumlah selalu tertulis.
/// Ketuk satu tahap untuk membuka daftarnya.
class DiagramAlur extends StatefulWidget {
  const DiagramAlur({super.key, required this.tahap});
  final List<TahapAlur> tahap;

  @override
  State<DiagramAlur> createState() => _DiagramAlurState();
}

class _DiagramAlurState extends State<DiagramAlur> {
  int? _sorot;
  static const _ramp = [
    Color(0xFF9AA5B1),
    Color(0xFF738191),
    Color(0xFF4F5D6B),
    Color(0xFF2B3640),
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final maks = widget.tahap.fold<int>(
      0,
      (a, b) => a > b.jumlah ? a : b.jumlah,
    );
    return Column(
      children: [
        for (var i = 0; i < widget.tahap.length; i++)
          MouseRegion(
            onEnter: (_) => setState(() => _sorot = i),
            onExit: (_) => setState(() => _sorot = null),
            child: InkWell(
              onTap: widget.tahap[i].onTap,
              child: Container(
                decoration: BoxDecoration(
                  color: _sorot == i ? const Color(0xFFF1F3F4) : null,
                  borderRadius: BorderRadius.circular(8),
                ),
                constraints: BoxConstraints(
                  minHeight: widget.tahap[i].jumlah == 0 ? 36 : 52,
                ),
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            widget.tahap[i].label,
                            style: widget.tahap[i].jumlah == 0
                                ? t.bodyMedium?.copyWith(color: warnaNetral)
                                : t.bodyMedium,
                          ),
                        ),
                        Text(
                          '${widget.tahap[i].jumlah}',
                          style: widget.tahap[i].jumlah == 0
                              ? t.bodyMedium?.copyWith(color: warnaNetral)
                              : t.titleSmall,
                        ),
                      ],
                    ),
                    if (widget.tahap[i].jumlah > 0) ...[
                      const SizedBox(height: 6),
                      LayoutBuilder(
                        builder: (context, c) {
                          final j = widget.tahap[i].jumlah;
                          final lebar = maks == 0 || j == 0
                              ? 3.0
                              : (c.maxWidth * j / maks).clamp(3.0, c.maxWidth);
                          return Container(
                            height: 8,
                            width: c.maxWidth,
                            alignment: Alignment.centerLeft,
                            decoration: BoxDecoration(
                              color: const Color(0xFFEEF0F3),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Container(
                              width: lebar,
                              decoration: BoxDecoration(
                                color:
                                    widget.tahap[i].warna ??
                                    _ramp[i.clamp(0, _ramp.length - 1)],
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                    if (widget.tahap[i].catatan != null) ...[
                      const SizedBox(height: 4),
                      Text(widget.tahap[i].catatan!, style: t.bodySmall),
                    ],
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Batang proporsi satu unit terhadap yang terbesar; menyorot saat kursor di atasnya.
class BatangProporsi extends StatelessWidget {
  const BatangProporsi({
    super.key,
    required this.nilai,
    required this.maks,
    this.sorot = false,
  });
  final double nilai;
  final double maks;
  final bool sorot;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final lebar = maks <= 0 || nilai <= 0
          ? 3.0
          : (c.maxWidth * nilai / maks).clamp(3.0, c.maxWidth);
      return Stack(
        children: [
          Container(
            height: 8,
            decoration: BoxDecoration(
              color: const Color(0xFFF1F3F4),
              borderRadius: BorderRadius.circular(4),
            ),
          ),
          Container(
            height: 8,
            width: lebar,
            decoration: BoxDecoration(
              color: sorot ? warnaGrafikPilih : warnaGrafikTerang,
              borderRadius: BorderRadius.circular(4),
            ),
          ),
        ],
      );
    },
  );
}
