import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/lokasi_aman.dart';
import '../models/models.dart';
import '../providers.dart';
import 'gagal_kirim.dart' show ambilFotoBukti;
import 'theme.dart';

/// Membuka lembar bukti terima. Hasilnya true bila terima tersimpan.
Future<bool> bukaLembarBuktiTerima(BuildContext context, PengirimanStop stop) =>
    showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      // Tarik ke bawah dimatikan: goresan tanda tangan ke bawah tidak boleh menutup lembar.
      enableDrag: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(12)),
      ),
      builder: (_) => LembarBuktiTerima(stop: stop),
    ).then((v) => v ?? false);

/// Goresan tanda tangan; kosong bila belum ada goresan.
class GoresanTtd extends ChangeNotifier {
  final List<List<Offset>> garis = [];
  DateTime? waktu;

  bool get kosong => garis.isEmpty;

  void mulai(Offset p) {
    waktu ??= DateTime.now();
    garis.add([p]);
    notifyListeners();
  }

  void tambah(Offset p) {
    if (garis.isEmpty) return;
    garis.last.add(p);
    notifyListeners();
  }

  void ulangi() {
    garis.clear();
    waktu = null;
    notifyListeners();
  }

  /// PNG putih dengan goresan hitam, skala 2x dari [ukuran]. Null bila kosong.
  Future<Uint8List?> ekspor(Size ukuran) async {
    if (kosong) return null;
    const skala = 2.0;
    final rec = ui.PictureRecorder();
    final c = Canvas(rec)..scale(skala);
    c.drawRect(Offset.zero & ukuran, Paint()..color = const Color(0xFFFFFFFF));
    _gambar(c, garis);
    final img = await rec.endRecording().toImage(
      (ukuran.width * skala).round(),
      (ukuran.height * skala).round(),
    );
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    return data?.buffer.asUint8List();
  }
}

void _gambar(Canvas c, List<List<Offset>> garis) {
  final cat = Paint()
    ..color = const Color(0xFF1A1A1A)
    ..strokeWidth = 3
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round
    ..style = PaintingStyle.stroke;
  for (final g in garis) {
    if (g.length == 1) {
      c.drawCircle(g.first, 1.5, cat..style = PaintingStyle.fill);
      cat.style = PaintingStyle.stroke;
      continue;
    }
    final p = Path()..moveTo(g.first.dx, g.first.dy);
    for (final o in g.skip(1)) {
      p.lineTo(o.dx, o.dy);
    }
    c.drawPath(p, cat);
  }
}

class _LukisTtd extends CustomPainter {
  _LukisTtd(this.goresan) : super(repaint: goresan);
  final GoresanTtd goresan;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    _gambar(canvas, goresan.garis);
  }

  @override
  bool shouldRepaint(_LukisTtd old) => old.goresan != goresan;
}

/// Kanvas tanda tangan jari. [onUkuran] melaporkan ukuran terakhir untuk ekspor.
class KanvasTandaTangan extends StatelessWidget {
  const KanvasTandaTangan({
    super.key,
    required this.goresan,
    required this.onUkuran,
    this.tinggi = 220,
  });
  final GoresanTtd goresan;
  final ValueChanged<Size> onUkuran;
  final double tinggi;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Kanvas tanda tangan penerima',
      child: Container(
        height: tinggi,
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: const Color(0xFFDADDE0)),
          borderRadius: BorderRadius.circular(12),
        ),
        clipBehavior: Clip.antiAlias,
        child: LayoutBuilder(
          builder: (context, box) {
            onUkuran(box.biggest);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (d) => goresan.mulai(d.localPosition),
              onPanUpdate: (d) => goresan.tambah(d.localPosition),
              child: CustomPaint(
                size: box.biggest,
                painter: _LukisTtd(goresan),
              ),
            );
          },
        ),
      ),
    );
  }
}

class LembarBuktiTerima extends ConsumerStatefulWidget {
  const LembarBuktiTerima({super.key, required this.stop});
  final PengirimanStop stop;

  @override
  ConsumerState<LembarBuktiTerima> createState() => _LembarBuktiTerimaState();
}

class _LembarBuktiTerimaState extends ConsumerState<LembarBuktiTerima> {
  final _goresan = GoresanTtd();
  final _nama = TextEditingController();
  Size _ukuran = Size.zero;
  MetodeTtd _metode = MetodeTtd.layar;
  Uint8List? _foto;
  bool _menyimpan = false;
  String? _galat;

  AturanTerima? get _aturan => widget.stop.aturanTerima;

  @override
  void initState() {
    super.initState();
    final a = _aturan;
    if (a != null && !a.bolehLayar) _metode = MetodeTtd.basah;
    _goresan.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _goresan.dispose();
    _nama.dispose();
    super.dispose();
  }

  bool get _lengkap {
    if (_aturan == null) return false;
    if (_metode == MetodeTtd.basah) return _foto != null;
    return !_goresan.kosong && _nama.text.trim().isNotEmpty;
  }

  Future<void> _ambilFoto() async {
    try {
      final f = await ambilFotoBukti();
      if (f != null && f.isEmpty) throw Exception('Foto kosong, ambil ulang');
      if (f != null && mounted) setState(() => _foto = f);
    } catch (e) {
      if (mounted) setState(() => _galat = _pesan(e));
    }
  }

  String _pesan(Object e) => e.toString().replaceFirst('Exception: ', '');

  Future<void> _simpan() async {
    setState(() {
      _menyimpan = true;
      _galat = null;
    });
    try {
      final layar = _metode == MetodeTtd.layar;
      final png = layar ? await _goresan.ekspor(_ukuran) : null;
      if (layar && (png == null || png.isEmpty)) {
        throw Exception('Tanda tangan masih kosong');
      }
      double? lat, lng;
      try {
        // Batas waktu: prompt izin yang tak dijawab atau GPS lambat tidak boleh menahan bukti.
        final l = await ambilLokasi().timeout(const Duration(seconds: 8));
        lat = l.posisi.latitude;
        lng = l.posisi.longitude;
      } catch (_) {
        // Tanpa lokasi tetap boleh disimpan.
      }
      await ref
          .read(repositoryProvider)
          .terimaStop(
            widget.stop.id,
            metode: _metode,
            ttdPng: png,
            foto: layar ? null : _foto,
            namaPenerima: layar ? _nama.text.trim() : null,
            waktu: (layar ? _goresan.waktu : null) ?? DateTime.now(),
            lat: lat,
            lng: lng,
          );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _menyimpan = false;
          _galat = _pesan(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final a = _aturan;
    final layar = _metode == MetodeTtd.layar;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Bukti terima', style: t.titleMedium),
              Text(widget.stop.customerNama, style: t.bodyMedium),
              const SizedBox(height: 8),
              Text(
                a == null
                    ? 'Aturan tanda tangan belum terkunci; hubungi inventory.'
                    : switch (a) {
                        AturanTerima.bebas => 'Tanda tangan layar atau basah',
                        AturanTerima.basah => 'Tanda tangan basah',
                        AturanTerima.basahMaterai =>
                          'Tanda tangan basah di atas materai',
                      },
                style: t.titleSmall,
              ),
              if (a != null && a.bolehLayar) ...[
                const SizedBox(height: 8),
                SegmentedButton<MetodeTtd>(
                  style: const ButtonStyle(
                    minimumSize: WidgetStatePropertyAll(Size(0, 44)),
                  ),
                  segments: const [
                    ButtonSegment(
                      value: MetodeTtd.layar,
                      label: Text('Tanda tangan layar'),
                    ),
                    ButtonSegment(
                      value: MetodeTtd.basah,
                      label: Text('Foto lembar basah'),
                    ),
                  ],
                  selected: {_metode},
                  onSelectionChanged: _menyimpan
                      ? null
                      : (s) => setState(() => _metode = s.first),
                ),
              ],
              const SizedBox(height: 12),
              if (a != null && layar) ...[
                TextField(
                  controller: _nama,
                  enabled: !_menyimpan,
                  textCapitalization: TextCapitalization.words,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(labelText: 'Nama penerima'),
                ),
                const SizedBox(height: 12),
                KanvasTandaTangan(
                  goresan: _goresan,
                  onUkuran: (s) => _ukuran = s,
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: _menyimpan || _goresan.kosong
                        ? null
                        : _goresan.ulangi,
                    child: const Text('Ulangi'),
                  ),
                ),
              ],
              if (a != null && !layar) ...[
                if (_foto != null)
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(
                      _foto!,
                      height: 200,
                      width: double.infinity,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const SizedBox(
                        height: 200,
                        child: Center(child: Text('Foto terambil')),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 44),
                  ),
                  onPressed: _menyimpan ? null : _ambilFoto,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text(_foto == null ? 'Foto lembar' : 'Foto ulang'),
                ),
              ],
              if (_galat != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _galat!,
                    style: t.bodyMedium?.copyWith(color: warnaBuruk),
                  ),
                ),
              const SizedBox(height: 12),
              Row(
                children: [
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: _menyimpan
                        ? null
                        : () => Navigator.pop(context, false),
                    child: const Text('Batal'),
                  ),
                  const Spacer(),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(44, 44),
                    ),
                    onPressed: _lengkap && !_menyimpan ? _simpan : null,
                    child: Text(
                      _menyimpan ? 'Menyimpan...' : 'Simpan dan tutup',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
