import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'gagal_kirim.dart';
import 'grafik.dart';
import 'komponen.dart';
import 'stok_page.dart' show ScanStokPage;
import 'surat_jalan.dart';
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

/// Jalankan aksi lalu muat ulang pengiriman, pesanan, dan stok (stok bertambah setelah retur diterima).
Future<void> _aksi(
  BuildContext context,
  WidgetRef ref,
  Future<void> Function() kerja,
) async {
  try {
    await kerja();
    ref
      ..invalidate(pengirimanProvider)
      ..invalidate(returProvider)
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
/// dan penyusunan pengiriman baru. Daftar bisa disaring menurut status.
class PengirimanPage extends ConsumerStatefulWidget {
  const PengirimanPage({super.key});

  @override
  ConsumerState<PengirimanPage> createState() => _PengirimanPageState();
}

class _PengirimanPageState extends ConsumerState<PengirimanPage> {
  PengirimanStatus? _status;

  @override
  Widget build(BuildContext context) {
    final saya = ref.watch(sessionProvider).value;
    final data = ref.watch(pengirimanProvider);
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
          if (saya?.role.bisaSiapkan ?? false) const _BarangPulang(),
          Expanded(
            child: data.when(
              loading: () => const RangkaDaftar(),
              error: (e, _) => StatusError(
                apa: 'daftar pengiriman',
                error: e,
                onCoba: () => ref.invalidate(pengirimanProvider),
              ),
              data: (rows) {
                if (rows.isEmpty) {
                  return StatusKosong(
                    judul: 'Belum ada pengiriman',
                    pesan: kurir
                        ? 'Tugas pengiriman dari gudang akan muncul di sini.'
                        : 'Susun pengiriman dari pesanan yang sudah siap angkut.',
                  );
                }
                final tampil = [
                  for (final g in rows)
                    if (_status == null || g.status == _status) g,
                ];
                return ListView(
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Row(
                        children: [
                          for (final s in <PengirimanStatus?>[
                            null,
                            ...PengirimanStatus.values,
                          ])
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: ChoiceChip(
                                label: Text(
                                  '${s?.label ?? 'Semua'} '
                                  '${rows.where((g) => s == null || g.status == s).length}',
                                ),
                                selected: _status == s,
                                onSelected: (_) => setState(() => _status = s),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (tampil.isEmpty)
                      const StatusKosong(
                        judul: 'Tidak ada pengiriman di status ini',
                        pesan: 'Pilih status lain di atas.',
                      ),
                    if (tampil.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                        child: StripAngka([
                          Angka('Pengiriman', '${tampil.length}'),
                          Angka(
                            'Berjalan',
                            '${tampil.where((g) => g.status == PengirimanStatus.berangkat).length}',
                            warna: warnaPerhatian,
                          ),
                          Angka(
                            'Terkirim',
                            '${tampil.fold<int>(0, (a, g) => a + g.stops.where((s) => s.status == StopStatus.terkirim).length)}'
                                '/${tampil.fold<int>(0, (a, g) => a + g.stops.length)}',
                            warna: warnaBaik,
                          ),
                        ]),
                      ),
                    for (final g in tampil)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                        child: _BarisPengiriman(g: g, kurir: kurir),
                      ),
                    if (kurir) _CustomerBaruDiantar(rows: rows),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Membuka WhatsApp ke customer. Kurir menghubungi customer dari tujuan antarannya sendiri.
Future<void> bukaWhatsappTujuan(BuildContext context, PengirimanStop s) async {
  final nomor = s.whatsapp;
  if (nomor == null || nomor.trim().isEmpty) return;
  final teks = s.kode == null
      ? 'Halo, saya kurir yang mengantar pesanan Anda.'
      : 'Halo, saya kurir yang mengantar pesanan ${s.kode}.';
  if (!await launchUrl(
        linkWhatsapp(nomor, teks: teks),
        mode: LaunchMode.externalApplication,
      ) &&
      context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Tidak bisa membuka WhatsApp.')),
    );
  }
}

/// Tombol WhatsApp di setiap tujuan; tanpa nomor, tombol mati dan menyebut alasannya.
class TombolWhatsappTujuan extends StatelessWidget {
  const TombolWhatsappTujuan({super.key, required this.stop});
  final PengirimanStop stop;

  @override
  Widget build(BuildContext context) {
    final ada = (stop.whatsapp ?? '').trim().isNotEmpty;
    return OutlinedButton.icon(
      onPressed: ada ? () => bukaWhatsappTujuan(context, stop) : null,
      icon: const Icon(Icons.chat_outlined, size: 18),
      label: Text(ada ? 'WhatsApp' : 'Nomor WhatsApp belum ada'),
    );
  }
}

/// Satu-satunya data customer yang dilihat kurir selain tujuan yang sedang berjalan: yang
/// selesai ia antar dalam N hari terakhir (N dari kebijakan `kurir_customer_hari`).
/// Database menerapkan batas yang sama, jadi daftar ini tidak bisa diperluas dari app.
class _CustomerBaruDiantar extends ConsumerWidget {
  const _CustomerBaruDiantar({required this.rows});
  final List<Pengiriman> rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hari =
        ref.watch(kebijakanProvider).value?['kurir_customer_hari']?.nilai ?? 3;
    final batas = DateTime.now().subtract(Duration(days: hari));
    final terbaru = <String, PengirimanStop>{};
    for (final g in rows) {
      for (final s in g.stops) {
        final at = s.selesaiAt;
        if (s.status != StopStatus.terkirim ||
            at == null ||
            at.isBefore(batas)) {
          continue;
        }
        final kunci = '${s.customerNama}|${s.alamat}';
        final lama = terbaru[kunci];
        if (lama == null || at.isAfter(lama.selesaiAt!)) terbaru[kunci] = s;
      }
    }
    final daftar = terbaru.values.toList()
      ..sort((a, b) => b.selesaiAt!.compareTo(a.selesaiAt!));
    if (daftar.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final fmt = DateFormat('d MMM, HH:mm', 'id_ID');
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: KartuHidup(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Customer yang baru diantar', style: t.titleMedium),
              const SizedBox(height: 2),
              Text(
                '$hari hari terakhir. Setelah itu datanya tidak terlihat lagi.',
                style: t.bodySmall,
              ),
              const SizedBox(height: 8),
              for (final s in daftar)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(s.customerNama, style: t.titleSmall),
                  subtitle: Text(
                    [
                      if (s.alamat != null) s.alamat!,
                      if (s.whatsapp != null) s.whatsapp!,
                    ].join(' · '),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(fmt.format(s.selesaiAt!), style: t.bodySmall),
                      IconButton(
                        tooltip: 'WhatsApp ${s.customerNama}',
                        icon: const Icon(Icons.chat_outlined),
                        onPressed: (s.whatsapp ?? '').trim().isEmpty
                            ? null
                            : () => bukaWhatsappTujuan(context, s),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Satu pengiriman dengan bilah hasil tujuannya: terkirim, gagal, dan yang belum selesai.
class _BarisPengiriman extends StatelessWidget {
  const _BarisPengiriman({required this.g, required this.kurir});
  final Pengiriman g;
  final bool kurir;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final n = g.stops.length;
    final kirim = g.stops.where((s) => s.status == StopStatus.terkirim).length;
    final gagal = g.stops.where((s) => s.status == StopStatus.gagal).length;
    final sisa = n - kirim - gagal;
    return KartuHidup(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.of(context).push<void>(
          MaterialPageRoute(builder: (_) => PengirimanDetail(id: g.id)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  AvatarInisial(
                    nama: g.kurirNama,
                    warna: _warna(g.status),
                    ikon: Icons.local_shipping_outlined,
                    ukuran: 36,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      kurir ? '$n tujuan' : '${g.kurirNama} · $n tujuan',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.titleSmall,
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: LabelStatus(g.status.label, _warna(g.status)),
                  ),
                  const Icon(Icons.chevron_right, size: 18, color: warnaNetral),
                ],
              ),
              const SizedBox(height: 6),
              if (n > 0)
                Semantics(
                  label: '$kirim terkirim, $gagal gagal, $sisa belum selesai',
                  child: ExcludeSemantics(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: SizedBox(
                        height: 8,
                        child: Row(
                          children: [
                            if (kirim > 0)
                              Expanded(
                                flex: kirim,
                                child: Container(color: warnaGrafikPilih),
                              ),
                            if (gagal > 0) ...[
                              if (kirim > 0) const SizedBox(width: 2),
                              Expanded(
                                flex: gagal,
                                child: Container(color: warnaBuruk),
                              ),
                            ],
                            if (sisa > 0) ...[
                              if (kirim + gagal > 0) const SizedBox(width: 2),
                              Expanded(
                                flex: sisa,
                                child: Container(
                                  color: const Color(0xFFE6E8EA),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              Text(
                [
                  tanggalPendek(g.dibuat),
                  '$kirim terkirim',
                  if (gagal > 0) '$gagal gagal',
                  if (sisa > 0) '$sisa belum selesai',
                ].join(' · '),
                style: t.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Gudang: barang gagal kirim yang pulang. Stok bertambah setelah inventory memeriksa
/// jumlah baik dan rusaknya.
class _BarangPulang extends ConsumerWidget {
  const _BarangPulang();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final menunggu = [
      for (final r in ref.watch(returProvider).value ?? const <ReturBarang>[])
        if (!r.diterima) r,
    ];
    if (menunggu.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Barang pulang, menunggu diterima', style: t.titleSmall),
          for (final r in menunggu)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${r.kode ?? 'Pesanan'} · ${r.customerNama}'),
              subtitle: Text(
                '${r.items.length} barang · gagal kirim ${tanggalPendek(r.dibuat)}',
                style: t.bodySmall,
              ),
              trailing: FilledButton(
                onPressed: () async {
                  final hasil = await showDialog<_HasilTerima>(
                    context: context,
                    builder: (_) => DialogTerimaRetur(retur: r),
                  );
                  if (hasil == null || !context.mounted) return;
                  await _aksi(
                    context,
                    ref,
                    () => ref
                        .read(repositoryProvider)
                        .terimaRetur(r.id, hasil.hasil, catatan: hasil.catatan),
                  );
                },
                child: const Text('Terima'),
              ),
            ),
        ],
      ),
    );
  }
}

typedef _HasilTerima = ({Map<String, HasilRetur> hasil, String? catatan});

/// Inventory menghitung barang yang pulang: jumlah baik dan rusak per barang. Kedua kolom
/// sengaja kosong dulu supaya dihitung, bukan disalin; jumlahnya harus sama dengan yang dibawa.
class DialogTerimaRetur extends StatefulWidget {
  const DialogTerimaRetur({super.key, required this.retur});
  final ReturBarang retur;

  @override
  State<DialogTerimaRetur> createState() => _DialogTerimaReturState();
}

class _DialogTerimaReturState extends State<DialogTerimaRetur> {
  late final _baik = [
    for (final _ in widget.retur.items) TextEditingController(),
  ];
  late final _rusak = [
    for (final _ in widget.retur.items) TextEditingController(),
  ];
  final _catatan = TextEditingController();

  @override
  void dispose() {
    for (final c in [..._baik, ..._rusak, _catatan]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _angka(TextEditingController c) => c.text.trim().isEmpty
      ? 0
      : double.tryParse(c.text.trim().replaceAll(',', '.'));

  bool _sesuai(int i) {
    final b = _angka(_baik[i]);
    final r = _angka(_rusak[i]);
    return b != null &&
        r != null &&
        b >= 0 &&
        r >= 0 &&
        _baik[i].text.trim().isNotEmpty &&
        b + r == widget.retur.items[i].qty;
  }

  double get _totalRusak =>
      [for (final c in _rusak) _angka(c) ?? 0].fold(0, (a, b) => a + b);

  bool get _siap =>
      [for (var i = 0; i < _baik.length; i++) _sesuai(i)].every((x) => x) &&
      (_totalRusak == 0 || _catatan.text.trim().isNotEmpty);

  void _kirim() {
    Navigator.of(context).pop((
      hasil: {
        for (var i = 0; i < widget.retur.items.length; i++)
          widget.retur.items[i].produkId: (
            baik: _angka(_baik[i])!,
            rusak: _angka(_rusak[i])!,
          ),
      },
      catatan: _catatan.text.trim().isEmpty ? null : _catatan.text.trim(),
    ));
  }

  static String _qty(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    const num = TextInputType.numberWithOptions(decimal: true);
    return AlertDialog(
      title: Text('Terima retur ${widget.retur.kode ?? ''}'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Hitung barang yang pulang. Jumlah baik ditambah rusak harus sama '
                'dengan yang dibawa. Yang baik menambah stok, yang rusak masuk karantina.',
                style: t.bodySmall,
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < widget.retur.items.length; i++) ...[
                Text(
                  '${widget.retur.items[i].produkNama}: dibawa ${_qty(widget.retur.items[i].qty)} ${widget.retur.items[i].satuan}',
                  style: t.titleSmall,
                ),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _baik[i],
                        keyboardType: num,
                        decoration: const InputDecoration(
                          labelText: 'Baik',
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: _rusak[i],
                        keyboardType: num,
                        decoration: const InputDecoration(
                          labelText: 'Rusak',
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
              ],
              TextField(
                controller: _catatan,
                decoration: InputDecoration(
                  labelText: _totalRusak > 0
                      ? 'Kondisi barang rusak (wajib)'
                      : 'Catatan (opsional)',
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _siap ? _kirim : null,
          child: const Text('Terima barang'),
        ),
      ],
    );
  }
}

/// Memuat satu pesanan: cari tujuannya dari kode, minta checklist barang dan jumlah yang
/// terangkut, lalu kirim ke server. Mengembalikan pesan untuk snackbar, atau null bila
/// kurir membatalkan dialog.
Future<String?> _muat(
  BuildContext context,
  WidgetRef ref,
  String pengirimanId,
  String raw,
) async {
  final kode = kodePesananDariIsi(raw);
  final g = ref
      .read(pengirimanProvider)
      .value
      ?.where((x) => x.id == pengirimanId)
      .firstOrNull;
  final stop = g?.stops
      .where((s) => s.kode == kode && s.status == StopStatus.menunggu)
      .firstOrNull;
  if (stop == null) return 'Kode $kode tidak ada di pengiriman ini';
  if (stop.diambil) return 'Pesanan $kode sudah dimuat';
  final muatan = await showDialog<Map<String, double>>(
    context: context,
    builder: (_) => DialogMuatan(stop: stop),
  );
  if (muatan == null) return null;
  try {
    await ref.read(repositoryProvider).ambilPesanan(pengirimanId, kode, muatan);
    ref.invalidate(pengirimanProvider);
    return '$kode dimuat.';
  } catch (e) {
    return e.toString().replaceFirst('Exception: ', '');
  }
}

/// Checklist muatan satu pesanan: kurir mencentang tiap barang dan mengisi jumlah yang
/// benar-benar naik ke truk. Jumlah sengaja tidak diisi dulu supaya dihitung, bukan disalin.
class DialogMuatan extends StatefulWidget {
  const DialogMuatan({super.key, required this.stop});
  final PengirimanStop stop;

  @override
  State<DialogMuatan> createState() => _DialogMuatanState();
}

class _DialogMuatanState extends State<DialogMuatan> {
  late final _centang = List<bool>.filled(widget.stop.items.length, false);
  late final _qty = [
    for (final _ in widget.stop.items) TextEditingController(),
  ];

  @override
  void dispose() {
    for (final c in _qty) {
      c.dispose();
    }
    super.dispose();
  }

  double? _angka(int i) =>
      double.tryParse(_qty[i].text.trim().replaceAll(',', '.'));

  bool get _lengkap => [
    for (var i = 0; i < _centang.length; i++)
      _centang[i] && (_angka(i) ?? 0) > 0,
  ].every((x) => x);

  void _kirim() {
    final hasil = <String, double>{};
    for (var i = 0; i < widget.stop.items.length; i++) {
      final id = widget.stop.items[i].produkId;
      hasil[id] = (hasil[id] ?? 0) + _angka(i)!;
    }
    Navigator.of(context).pop(hasil);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      title: Text('Muatan ${widget.stop.kode ?? ''}'),
      content: SizedBox(
        width: 360,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Centang tiap barang yang naik ke truk dan isi jumlahnya.',
                style: t.bodySmall,
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < widget.stop.items.length; i++)
                Row(
                  children: [
                    Checkbox(
                      value: _centang[i],
                      onChanged: (v) =>
                          setState(() => _centang[i] = v ?? false),
                    ),
                    Expanded(
                      child: Text(
                        '${widget.stop.items[i].produkNama} (${widget.stop.items[i].satuan})',
                      ),
                    ),
                    SizedBox(
                      width: 84,
                      child: TextField(
                        controller: _qty[i],
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Jumlah',
                          isDense: true,
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _lengkap ? _kirim : null,
          child: const Text('Konfirmasi muatan'),
        ),
      ],
    );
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
    builder: (_) => const DialogTeks(
      judul: 'Ketik kode pesanan',
      label: 'Kode, mis. PSN-0042',
      aksi: 'Lanjut',
      kapital: true,
    ),
  );
  if (hasil == null || !context.mounted) return;
  final pesan = await _muat(context, ref, pengirimanId, hasil);
  if (pesan == null || !context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(pesan)));
}

/// Scan QR pesanan saat memuat barang. Tiap kode yang cocok membuka checklist muatan.
class ScanAmbilPage extends ConsumerStatefulWidget {
  const ScanAmbilPage({super.key, required this.id});
  final String id;

  @override
  ConsumerState<ScanAmbilPage> createState() => _ScanAmbilPageState();
}

class _ScanAmbilPageState extends ConsumerState<ScanAmbilPage> {
  final _terakhir = <String, DateTime>{};
  bool _sedang =
      false; // dialog muatan terbuka: abaikan bacaan kamera berikutnya

  Future<void> _proses(String raw) async {
    if (_sedang) return;
    final sekarang = DateTime.now();
    final lalu = _terakhir[raw];
    if (lalu != null &&
        sekarang.difference(lalu) < const Duration(seconds: 2)) {
      return; // kamera membaca QR yang sama berkali-kali
    }
    _terakhir[raw] = sekarang;
    _sedang = true;
    final pesan = await _muat(context, ref, widget.id, raw);
    _sedang = false;
    if (pesan == null || !mounted) return;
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
                      '$diambil dari $total pesanan dimuat',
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
                  'Semua pesanan sudah dimuat. Kembali untuk menekan Berangkat.',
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
      builder: (_) => const DialogTeks(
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
              child: KartuHidup(
                margin: EdgeInsets.zero,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      AvatarInisial(
                        nama: g.kurirNama,
                        warna: _warna(g.status),
                        ikon: Icons.local_shipping_outlined,
                        ukuran: 44,
                      ),
                      const SizedBox(width: 12),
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
                      'Muatan: ${g.stops.where((s) => s.diambil).length} dari ${g.stops.length} pesanan sudah dimuat.'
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
            for (final s in g.stops) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: KartuHidup(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 28,
                              height: 28,
                              alignment: Alignment.center,
                              margin: const EdgeInsets.only(right: 10),
                              decoration: BoxDecoration(
                                color: _warnaStop(s.status)
                                    .withValues(alpha: 0.14),
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                '${s.urutan}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: _warnaStop(s.status),
                                ),
                              ),
                            ),
                            Expanded(
                              child: Text(s.customerNama, style: t.titleSmall),
                            ),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 140),
                              child: LabelStatus(
                                g.status == PengirimanStatus.disiapkan
                                    ? (s.diambil
                                          ? 'Sudah dimuat'
                                          : 'Belum dimuat')
                                    : s.status.label,
                                g.status == PengirimanStatus.disiapkan
                                    ? (s.diambil ? warnaBaik : warnaPerhatian)
                                    : _warnaStop(s.status),
                              ),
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
                        if (milikKurir)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: TombolWhatsappTujuan(stop: s),
                            ),
                          ),
                        if (s.status == StopStatus.terkirim)
                          _BuktiTerimaStop(stop: s, kurirNama: g.kurirNama),
                        if (saya?.role.bisaAturPengiriman ?? false)
                          _CetakSuratJalan(stop: s, kurirNama: g.kurirNama),
                        if (s.status == StopStatus.gagal && s.catatan != null)
                          Text('Alasan: ${s.catatan}', style: t.bodySmall),
                        if (s.status == StopStatus.gagal)
                          RiwayatPercobaan(stopId: s.id),
                        if (milikKurir &&
                            g.status == PengirimanStatus.berangkat &&
                            s.status == StopStatus.menunggu)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: AksiTujuanKurir(
                              stop: s,
                              onNavigasi: () => _navigasi(context, s),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Pilih kurir dan pesanan siap angkut; urutan tap = urutan tujuan.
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
                        'Tidak ada pesanan siap angkut yang belum dikirim.',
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

/// Surat jalan per tujuan untuk inventory; "Perlu materai" mengingatkan menempel sebelum berangkat.
class _CetakSuratJalan extends ConsumerWidget {
  const _CetakSuratJalan({required this.stop, required this.kurirNama});
  final PengirimanStop stop;
  final String kurirNama;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pesanan = ref
        .watch(pesananProvider)
        .value
        ?.where((p) => p.id == stop.pesananId)
        .firstOrNull;
    if (pesanan == null) return const SizedBox.shrink();
    final cabang = ref
        .watch(cabangProvider)
        .value
        ?.where((c) => c.id == pesanan.cabangId)
        .firstOrNull;
    final materai = stop.aturanTerima?.materai ?? false;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
            onPressed: () => Printing.layoutPdf(
              name: 'Surat jalan ${pesanan.kode ?? pesanan.id}',
              onLayout: (_) async => Uint8List.fromList(
                await suratJalanPdf(
                  pesanan: pesanan,
                  cabangNama: cabang?.nama ?? '',
                  alamatKirim: stop.alamat,
                  kurirNama: kurirNama,
                  inventoryNama: pesanan.siapOlehNama,
                  materai: materai,
                ),
              ),
            ),
            icon: const Icon(Icons.print_outlined),
            label: const Text('Cetak surat jalan'),
          ),
          if (materai) const LabelStatus('Perlu materai', warnaPerhatian),
        ],
      ),
    );
  }
}

/// Baris "Diterima ..." pada tujuan terkirim, dan cetak ulang bukti layar.
class _BuktiTerimaStop extends ConsumerWidget {
  const _BuktiTerimaStop({required this.stop, required this.kurirNama});
  final PengirimanStop stop;
  final String kurirNama;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = ref.watch(buktiTerimaProvider(stop.id)).value ?? stop.bukti;
    if (b == null) return const SizedBox.shrink();
    final pesanan = ref
        .watch(pesananProvider)
        .value
        ?.where((p) => p.id == stop.pesananId)
        .firstOrNull;
    final layar = b.metode == MetodeTtd.layar;
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Wrap(
        spacing: 12,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Diterima ${b.namaPenerima ?? '-'}, '
            '${DateFormat.Hm().format(b.waktu)}, '
            '${layar ? 'tanda tangan layar' : 'tanda tangan basah'}',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (layar && pesanan != null)
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(44, 44)),
              onPressed: () async {
                final pesan = ScaffoldMessenger.of(context);
                final png = b.ttdPath == null
                    ? null
                    : await ref
                          .read(repositoryProvider)
                          .unduhBukti(b.ttdPath!)
                          .catchError((_) => null);
                if (png == null) {
                  pesan.showSnackBar(
                    const SnackBar(
                      content: Text('Gambar tanda tangan tidak bisa dibuka'),
                    ),
                  );
                  return;
                }
                final cabang = ref
                    .read(cabangProvider)
                    .value
                    ?.where((c) => c.id == pesanan.cabangId)
                    .firstOrNull;
                await Printing.layoutPdf(
                  name: 'Bukti terima ${pesanan.kode ?? pesanan.id}',
                  onLayout: (_) async => Uint8List.fromList(
                    await suratJalanPdf(
                      pesanan: pesanan,
                      cabangNama: cabang?.nama ?? '',
                      alamatKirim: stop.alamat,
                      kurirNama: kurirNama,
                      inventoryNama: pesanan.siapOlehNama,
                      materai: false,
                      tandaTangan: png,
                      namaPenerima: b.namaPenerima,
                      waktuTtd: b.waktu,
                    ),
                  ),
                );
              },
              child: const Text('Cetak bukti terima'),
            ),
        ],
      ),
    );
  }
}
