import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/belanja.dart';
import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'grafik.dart';
import 'komponen.dart';
import 'pesanan_form.dart';
import 'theme.dart';

Color warnaRetensi(StatusRetensi s) => switch (s) {
  StatusRetensi.terlambat => warnaBuruk,
  StatusRetensi.jatuhTempo => warnaPerhatian,
  StatusRetensi.aman => warnaBaik,
  StatusRetensi.belumCukup || StatusRetensi.tanpaRiwayat => warnaNetral,
};

String _tgl(DateTime d) => DateFormat('d MMM', 'id_ID').format(d);

String _qty(double v) {
  final bulat = v.roundToDouble() == v;
  return bulat ? v.toInt().toString() : v.toStringAsFixed(1);
}

/// Posisi hari sejak order terakhir terhadap kebiasaan customer: penanda pertama di jeda
/// biasanya, penanda kedua di batas terlambat. Statusnya selalu tertulis di samping.
class BatangJeda extends StatelessWidget {
  const BatangJeda({super.key, required this.b});
  final BelanjaCustomer b;

  @override
  Widget build(BuildContext context) {
    final jeda = b.jeda;
    final sejak = b.hariSejak;
    if (jeda == null || sejak == null) return const SizedBox.shrink();
    final skala = jeda * 2.0;
    final isi = (sejak / skala).clamp(0.0, 1.0);
    return Semantics(
      label: 'Hari sejak order terakhir $sejak dari jeda biasanya $jeda hari',
      child: ExcludeSemantics(
        child: SizedBox(
          height: 10,
          child: LayoutBuilder(
            builder: (context, c) => Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  height: 8,
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1F3F4),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                Container(
                  height: 8,
                  width: (c.maxWidth * isi).clamp(3.0, c.maxWidth),
                  margin: const EdgeInsets.only(top: 1),
                  decoration: BoxDecoration(
                    color: warnaRetensi(b.status),
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
                for (final f in const [0.5, 0.75])
                  Positioned(
                    left: c.maxWidth * f - 1,
                    top: 0,
                    child: Container(
                      width: 2,
                      height: 10,
                      color: teksUtama.withValues(alpha: 0.55),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Daftar belanja satu customer: kebiasaan order, perkiraan order berikutnya, dan tiap produk
/// yang biasa dibeli. Dipakai di lembar detail customer dan di halaman Retensi.
class DaftarBelanjaCustomer extends ConsumerWidget {
  const DaftarBelanjaCustomer({
    super.key,
    required this.customer,
    this.aksi = true,
  });
  final Customer customer;

  /// Tampilkan tombol hubungi dan pesan ulang.
  final bool aksi;

  Future<void> _wa(BuildContext context, BelanjaCustomer b) async {
    final messenger = ScaffoldMessenger.of(context);
    final lewat = [
      for (final p in b.produk)
        if (p.lewatKebiasaan) p.nama,
    ].take(3);
    final teks =
        'Halo ${customer.pemilik ?? customer.nama}, ini dari Utomodeck. '
        '${lewat.isEmpty ? 'Stok kebutuhan atap di toko masih cukup?' : 'Stok ${lewat.join(', ')} masih cukup?'} '
        'Kami siap kirim bila perlu.';
    try {
      if (await launchUrl(
        linkWhatsapp(customer.whatsapp!, teks: teks),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } catch (_) {}
    messenger.showSnackBar(
      const SnackBar(
        content: Text('WhatsApp tidak bisa dibuka dari perangkat ini.'),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final role = ref.watch(sessionProvider).value?.role;
    final belanja = ref.watch(belanjaProvider);
    return belanja.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text('Memuat daftar belanja…'),
      ),
      error: (e, _) => Row(
        children: [
          const Expanded(child: Text('Gagal memuat daftar belanja.')),
          TextButton(
            onPressed: () => ref.invalidate(pesananProvider),
            child: const Text('Coba lagi'),
          ),
        ],
      ),
      data: (m) {
        final b = m[customer.id] ?? BelanjaCustomer.kosong(customer.id);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Daftar belanja', style: t.titleSmall),
            const SizedBox(height: 6),
            LabelStatus(b.status.label, warnaRetensi(b.status), tebal: true),
            const SizedBox(height: 4),
            Text(b.ringkas, style: t.bodySmall),
            if (b.jeda != null) ...[
              const SizedBox(height: 8),
              BatangJeda(b: b),
              const SizedBox(height: 4),
              Text(
                'Penanda: biasanya order (${b.jeda} hari) dan batas terlambat '
                '(${(b.jeda! * faktorTerlambat).round()} hari).',
                style: t.bodySmall,
              ),
            ],
            if (b.perkiraan != null) ...[
              const SizedBox(height: 8),
              Text(
                b.status == StatusRetensi.aman
                    ? 'Perkiraan order berikutnya ${_tgl(b.perkiraan!)}'
                    : 'Seharusnya order sekitar ${_tgl(b.perkiraan!)}',
                style: t.bodyMedium,
              ),
            ],
            if (b.jumlahOrder > 0)
              Text(
                '${b.jumlahOrder} order disetujui · rata-rata ${rupiah(b.rataNilai)} per order',
                style: t.bodySmall,
              ),
            if (b.produk.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final p in b.produk)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(p.nama, style: t.bodyMedium),
                            Text(
                              'biasa ${_qty(p.rataQty)} ${p.satuan} · ${p.jumlahOrder}x order'
                              '${p.jeda == null ? '' : ' · tiap ${p.jeda} hari'}',
                              style: t.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            p.hariSejak <= 0
                                ? 'hari ini'
                                : '${p.hariSejak} hari lalu',
                            style: t.bodySmall,
                          ),
                          if (p.lewatKebiasaan)
                            Text(
                              'lewat kebiasaan',
                              style: t.bodySmall?.copyWith(
                                color: warnaPerhatian,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
            if (aksi && b.jumlahOrder > 0) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (customer.whatsapp != null &&
                      customer.whatsapp!.isNotEmpty)
                    OutlinedButton(
                      onPressed: () => _wa(context, b),
                      child: const Text('Hubungi lewat WhatsApp'),
                    ),
                  if (role == UserRole.sales)
                    FilledButton(
                      onPressed: () => Navigator.of(context).push<bool>(
                        MaterialPageRoute(
                          builder: (_) => PesananForm(
                            customer: customer,
                            awal: [
                              for (final p in b.produk)
                                (
                                  produkId: p.produkId,
                                  qty: p.rataQty.roundToDouble() == 0
                                      ? 1
                                      : p.rataQty.roundToDouble(),
                                ),
                            ],
                          ),
                        ),
                      ),
                      child: const Text('Pesan ulang'),
                    ),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

/// Halaman Retensi: customer yang perlu dihubungi lebih dulu, bisa disaring per status dan,
/// untuk atasan sales, per sales. Ketuk satu customer untuk membuka daftar belanjanya.
class RetensiView extends ConsumerStatefulWidget {
  const RetensiView({super.key});

  @override
  ConsumerState<RetensiView> createState() => _RetensiViewState();
}

class _RetensiViewState extends ConsumerState<RetensiView> {
  // null = "Perlu dihubungi" (terlambat + jatuh tempo); sentinel semua dipisah.
  StatusRetensi? _status;
  bool _semua = false;
  String? _sales;

  @override
  void initState() {
    super.initState();
    final awal = ref.read(tampilanCustomerProvider).status;
    if (awal != null) _status = awal;
  }

  bool _cocok(BelanjaCustomer b) {
    if (_sales != null && b.salesId != _sales) return false;
    if (_semua) return true;
    if (_status != null) return b.status == _status;
    return b.status.perluDihubungi;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final role = ref.watch(sessionProvider).value?.role;
    final customers = ref.watch(customersProvider).value ?? const <Customer>[];
    final belanja = ref.watch(belanjaProvider);
    return belanja.when(
      loading: () => const RangkaDaftar(),
      error: (e, _) => StatusError(
        apa: 'data retensi',
        error: e,
        onCoba: () => ref.invalidate(pesananProvider),
      ),
      data: (m) {
        final gabung = [
          for (final c in customers)
            (c, m[c.id] ?? BelanjaCustomer.kosong(c.id)),
        ];
        final ringkasan = RingkasanRetensi.dari([for (final g in gabung) g.$2]);
        final sales = <String, String>{
          for (final g in gabung)
            if (g.$2.salesId != null) g.$2.salesId!: g.$2.salesNama ?? 'Sales',
        };
        final daftar =
            [
              for (final g in gabung)
                if (_cocok(g.$2)) g,
            ]..sort((a, b) {
              final x = bandingRetensi(a.$2, b.$2);
              return x != 0 ? x : a.$1.nama.compareTo(b.$1.nama);
            });
        final pilihan = <(String, StatusRetensi?, bool, int)>[
          ('Perlu dihubungi', null, false, ringkasan.perluDihubungi),
          for (final s in StatusRetensi.values)
            (s.label, s, false, ringkasan.jumlah[s] ?? 0),
          ('Semua', null, true, gabung.length),
        ];
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  ringkasan.perluDihubungi == 0
                      ? 'Tidak ada customer yang terlambat order.'
                      : '${ringkasan.perluDihubungi} customer perlu dihubungi'
                            '${ringkasan.berisiko > 0 ? ' · perkiraan order yang berisiko hilang ${rupiah(ringkasan.berisiko)}' : ''}',
                  style: t.titleSmall,
                ),
              ),
            ),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  for (final (label, s, semua, n) in pilihan)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text('$label $n'),
                        selected: semua ? _semua : (!_semua && _status == s),
                        onSelected: (_) => setState(() {
                          _semua = semua;
                          _status = s;
                        }),
                      ),
                    ),
                ],
              ),
            ),
            if (role != UserRole.sales && sales.length > 1)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: DropdownButtonFormField<String?>(
                  initialValue: _sales,
                  decoration: const InputDecoration(labelText: 'Sales'),
                  items: [
                    const DropdownMenuItem(
                      value: null,
                      child: Text('Semua sales'),
                    ),
                    for (final e in sales.entries)
                      DropdownMenuItem(value: e.key, child: Text(e.value)),
                  ],
                  onChanged: (v) => setState(() => _sales = v),
                ),
              ),
            const Divider(),
            Expanded(
              child: daftar.isEmpty
                  ? StatusKosong(
                      judul: customers.isEmpty
                          ? 'Belum ada customer'
                          : 'Tidak ada customer di kelompok ini',
                      pesan: customers.isEmpty
                          ? 'Customer yang kelihatan oleh Anda muncul di sini.'
                          : 'Pilih kelompok lain di atas, atau lihat Semua.',
                    )
                  : ListView.separated(
                      itemCount: daftar.length,
                      separatorBuilder: (_, _) => const Divider(),
                      itemBuilder: (_, i) => BarisRetensi(
                        customer: daftar[i].$1,
                        b: daftar[i].$2,
                        tampilSales: role != UserRole.sales,
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class BarisRetensi extends StatelessWidget {
  const BarisRetensi({
    super.key,
    required this.customer,
    required this.b,
    required this.tampilSales,
  });
  final Customer customer;
  final BelanjaCustomer b;
  final bool tampilSales;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return InkWell(
      onTap: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(customer.nama, style: t.titleLarge),
                const SizedBox(height: 12),
                DaftarBelanjaCustomer(customer: customer),
              ],
            ),
          ),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    customer.nama,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.titleSmall,
                  ),
                ),
                const SizedBox(width: 8),
                LabelStatus(
                  b.status.label,
                  warnaRetensi(b.status),
                  tebal: true,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(b.ringkas, style: t.bodySmall),
            if (b.jeda != null) ...[
              const SizedBox(height: 8),
              BatangJeda(b: b),
            ],
            if ((tampilSales && b.salesNama != null) || b.rataNilai > 0) ...[
              const SizedBox(height: 6),
              Text(
                [
                  if (tampilSales && b.salesNama != null) b.salesNama!,
                  if (b.rataNilai > 0)
                    'rata-rata ${rupiah(b.rataNilai)} per order',
                ].join(' · '),
                style: t.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Kartu ringkasan retensi di Beranda: berapa customer di tiap status dan siapa yang paling
/// perlu dihubungi. Ketuk satu tahap untuk membuka halaman Customer di kelompok itu.
class KartuRetensi extends ConsumerWidget {
  const KartuRetensi({super.key, required this.pindah});

  /// Membuka halaman Customer (menu Customer pada Beranda).
  final VoidCallback pindah;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final role = ref.watch(sessionProvider).value?.role;
    final customers = ref.watch(customersProvider).value;
    final belanja = ref.watch(belanjaProvider);
    return belanja.when(
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
      data: (m) {
        if (customers == null || customers.isEmpty) {
          return const SizedBox.shrink();
        }
        final gabung = [
          for (final c in customers)
            (c, m[c.id] ?? BelanjaCustomer.kosong(c.id)),
        ];
        final r = RingkasanRetensi.dari([for (final g in gabung) g.$2]);
        void buka(StatusRetensi? s) {
          ref
              .read(tampilanCustomerProvider.notifier)
              .set(TampilanCustomer(retensi: true, status: s));
          pindah();
        }

        TahapAlur tahap(StatusRetensi s) => TahapAlur(
          label: s.label,
          jumlah: r.jumlah[s] ?? 0,
          warna: warnaRetensi(s),
          onTap: () => buka(s),
        );
        final prioritas = ([
          for (final g in gabung)
            if (g.$2.status.perluDihubungi) g,
        ]..sort((a, b) => bandingRetensi(a.$2, b.$2))).take(3).toList();
        // Atasan sales melihat siapa yang paling banyak customer terlambatnya.
        final perSales = <String, (String, int)>{};
        if (role != UserRole.sales) {
          for (final g in gabung) {
            final id = g.$2.salesId;
            if (id == null || g.$2.status != StatusRetensi.terlambat) continue;
            final lama = perSales[id];
            perSales[id] = (g.$2.salesNama ?? 'Sales', (lama?.$2 ?? 0) + 1);
          }
        }
        final urutSales = perSales.values.toList()
          ..sort((a, b) => b.$2.compareTo(a.$2));
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: KartuGrafik(
            judul: 'Retensi customer',
            keterangan: r.perluDihubungi == 0
                ? 'Semua customer yang punya riwayat masih sesuai kebiasaan ordernya.'
                : '${r.perluDihubungi} customer sudah lewat atau mendekati jeda order biasanya'
                      '${r.berisiko > 0 ? ' · perkiraan order berisiko ${rupiah(r.berisiko)}' : ''}',
            onTap: () => buka(null),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DiagramAlur(
                  tahap: [
                    tahap(StatusRetensi.terlambat),
                    tahap(StatusRetensi.jatuhTempo),
                    tahap(StatusRetensi.aman),
                    tahap(StatusRetensi.belumCukup),
                    tahap(StatusRetensi.tanpaRiwayat),
                  ],
                ),
                if (prioritas.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('Paling perlu dihubungi', style: t.titleSmall),
                  for (final g in prioritas)
                    InkWell(
                      onTap: () => buka(g.$2.status),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                g.$1.nama,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              g.$2.status == StatusRetensi.terlambat
                                  ? 'lewat ${g.$2.lewatHari} hari'
                                  : 'jatuh tempo',
                              style: t.bodySmall?.copyWith(
                                color: warnaRetensi(g.$2.status),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
                if (urutSales.length > 1) ...[
                  const SizedBox(height: 12),
                  Text('Customer terlambat per sales', style: t.titleSmall),
                  const SizedBox(height: 4),
                  for (final s in urutSales.take(5))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: Text(
                              s.$1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Expanded(
                            flex: 4,
                            child: BatangProporsi(
                              nilai: s.$2.toDouble(),
                              maks: urutSales.first.$2.toDouble(),
                            ),
                          ),
                          SizedBox(
                            width: 28,
                            child: Text('${s.$2}', textAlign: TextAlign.end),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
