import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'format.dart';
import 'komponen.dart';
import 'pesanan_detail.dart';
import 'pesanan_form.dart';
import 'theme.dart';

/// Daftar pesanan dengan saringan status. Sales melihat miliknya, admin melihat cabangnya.
class PesananList extends ConsumerStatefulWidget {
  const PesananList({super.key, this.statusAwal, this.perluSiapAwal = false});
  final PesananStatus? statusAwal;

  /// Awal di saringan "Perlu disiapkan" (untuk inventory).
  final bool perluSiapAwal;

  @override
  ConsumerState<PesananList> createState() => _PesananListState();
}

class _PesananListState extends ConsumerState<PesananList> {
  late PesananStatus? _filter = widget.statusAwal;
  late bool _perluSiap = widget.perluSiapAwal;

  void _baru() =>
      Navigator.of(context)
          .push<bool>(MaterialPageRoute(builder: (_) => const PesananForm()));

  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(sessionProvider).value;
    final data = ref.watch(pesananProvider);
    final sales = profile?.role == UserRole.sales;
    final semua = data.value ?? const <Pesanan>[];
    bool perlu(Pesanan o) => o.status == PesananStatus.disetujui && !o.siap;
    final bisaSiapkan = profile?.role.bisaSiapkan ?? false;
    final tampil = _perluSiap
        ? semua.where(perlu).toList()
        : _filter == null
        ? semua
        : semua.where((o) => o.status == _filter).toList();

    return KolomTengah(
      child: Column(
        children: [
          const Align(alignment: Alignment.centerLeft, child: FilterCabang()),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        _Saringan(
                          label: 'Semua (${semua.length})',
                          dipilih: _filter == null && !_perluSiap,
                          onTap: () => setState(() {
                            _filter = null;
                            _perluSiap = false;
                          }),
                        ),
                        if (bisaSiapkan)
                          _Saringan(
                            label:
                                'Perlu disiapkan (${semua.where(perlu).length})',
                            dipilih: _perluSiap,
                            onTap: () => setState(() {
                              _filter = null;
                              _perluSiap = true;
                            }),
                          ),
                        for (final s in PesananStatus.values)
                          _Saringan(
                            label:
                                '${s.label} (${semua.where((o) => o.status == s).length})',
                            dipilih: _filter == s && !_perluSiap,
                            onTap: () => setState(() {
                              _filter = s;
                              _perluSiap = false;
                            }),
                          ),
                      ],
                    ),
                  ),
                ),
                if (sales) ...[
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: 'Pesanan baru',
                    onPressed: _baru,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ],
            ),
          ),
          const Divider(),
          Expanded(
            child: data.when(
              loading: () => const RangkaDaftar(),
              error: (e, _) => StatusError(
                apa: 'daftar pesanan',
                error: e,
                onCoba: () => ref.invalidate(pesananProvider),
              ),
              data: (_) {
                if (tampil.isNotEmpty) {
                  return RefreshIndicator(
                    onRefresh: () => ref.refresh(pesananProvider.future),
                    child: DaftarKartu(
                      header: StripAngka([
                        Angka('Pesanan', '${tampil.length}'),
                        Angka(
                          'Nilai',
                          rupiah(tampil.fold<num>(0, (a, o) => a + o.total)),
                        ),
                        Angka(
                          'Menunggu',
                          '${tampil.where((o) => o.status == PesananStatus.diajukan).length}',
                          warna: warnaPerhatian,
                        ),
                      ]),
                      itemCount: tampil.length,
                      itemBuilder: (_, i) => _BarisPesanan(
                        pesanan: tampil[i],
                        tampilkanSales: !sales,
                      ),
                    ),
                  );
                }
                if (semua.isEmpty) {
                  return StatusKosong(
                    judul: 'Belum ada pesanan',
                    pesan: sales
                        ? 'Buat pesanan dari tombol + di atas, atau dari tombol keranjang di daftar Customer.'
                        : 'Pesanan yang diajukan sales cabang ini akan muncul di sini.',
                    aksi: sales ? 'Pesanan baru' : null,
                    onAksi: sales ? _baru : null,
                  );
                }
                return StatusKosong(
                  judul: _perluSiap
                      ? 'Tidak ada pesanan yang perlu disiapkan'
                      : 'Tidak ada pesanan ${_filter!.label.toLowerCase()}',
                  pesan: 'Pesanan dengan status lain masih ada.',
                  aksi: 'Tampilkan semua',
                  onAksi: () => setState(() {
                    _filter = null;
                    _perluSiap = false;
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Saringan extends StatelessWidget {
  const _Saringan({
    required this.label,
    required this.dipilih,
    required this.onTap,
  });
  final String label;
  final bool dipilih;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 8),
    child: ChoiceChip(
      label: Text(label),
      selected: dipilih,
      onSelected: (_) => onTap(),
    ),
  );
}

class _BarisPesanan extends StatelessWidget {
  const _BarisPesanan({required this.pesanan, required this.tampilkanSales});
  final Pesanan pesanan;
  final bool tampilkanSales;

  @override
  Widget build(BuildContext context) {
    final p = pesanan;
    final sales = tampilkanSales && p.salesNama != null
        ? ' · ${p.salesNama}'
        : '';
    final hariTunggu = DateTime.now().difference(p.tanggal).inDays;
    final tunggu = p.status == PesananStatus.diajukan && hariTunggu >= 1
        ? ' · menunggu $hariTunggu hari'
        : '';
    return KartuBaris(
      leading: AvatarInisial(
        nama: p.customerNama,
        warna: warnaPesanan(p.status),
      ),
      judul: p.customerNama,
      sub:
          '${tanggalPendek(p.tanggal)} · ${p.items.length} produk$sales$tunggu',
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            rupiahPenuh(p.total),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 2),
          LabelStatus(p.labelStatus, warnaPesanan(p.status)),
        ],
      ),
      onTap: () => Navigator.of(
        context,
      ).push<void>(MaterialPageRoute(builder: (_) => PesananDetail(id: p.id))),
    );
  }
}
