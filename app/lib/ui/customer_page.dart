import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'customer_detail.dart';
import 'customer_form.dart';
import 'filter_bar.dart';
import 'format.dart';
import 'komponen.dart';
import 'pesanan_form.dart';
import 'retensi.dart';
import 'theme.dart';

class CustomerPage extends ConsumerWidget {
  const CustomerPage({super.key, this.tombolPesan = false});

  /// Tampilkan tombol buat pesanan di tiap baris (dipakai halaman sales).
  final bool tombolPesan;

  Future<void> _tambah(BuildContext context, WidgetRef ref) async {
    final tersimpan = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => const CustomerForm()));
    if (tersimpan == true) {
      ref.invalidate(customersProvider);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(customersTerfilterProvider);
    final semua = ref.watch(customersProvider).value ?? const [];
    final profil = ref.watch(sessionProvider).value;
    // Owner lintas cabang: customer wajib punya cabang, jadi ditambah oleh peran cabang.
    final bisaTulis =
        (profil?.role.bisaTulisCustomer ?? false) && profil?.cabangId != null;

    final tampilan = ref.watch(tampilanCustomerProvider);
    final bisaRetensi =
        profil != null &&
        (profil.role == UserRole.sales || profil.role.dashboardKomprehensif);
    final retensi = bisaRetensi && tampilan.retensi;

    return KolomTengah(
      child: Column(
        children: [
          const Align(alignment: Alignment.centerLeft, child: FilterCabang()),
          if (bisaRetensi)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Semua customer')),
                  ButtonSegment(value: true, label: Text('Retensi')),
                ],
                selected: {retensi},
                onSelectionChanged: (s) => ref
                    .read(tampilanCustomerProvider.notifier)
                    .set(TampilanCustomer(retensi: s.first)),
              ),
            ),
          if (retensi)
            const Expanded(child: RetensiView())
          else ...[
            FilterBar(
              aksi: bisaTulis
                  ? IconButton.filled(
                      tooltip: 'Tambah customer',
                      onPressed: () => _tambah(context, ref),
                      icon: const Icon(Icons.add),
                    )
                  : null,
            ),
            const Divider(),
            Expanded(
              child: data.when(
                loading: () => const RangkaDaftar(),
                error: (e, _) => StatusError(
                  apa: 'daftar customer',
                  error: e,
                  onCoba: () => ref.invalidate(customersProvider),
                ),
                data: (list) {
                  if (list.isNotEmpty) {
                    int n(CustomerStatus s) =>
                        list.where((c) => c.status == s).length;
                    return DaftarKartu(
                      header: StripAngka([
                        Angka('Customer', '${list.length}'),
                        Angka(
                          'Aktif',
                          '${n(CustomerStatus.aktif)}',
                          warna: warnaBaik,
                        ),
                        Angka(
                          'Prospek',
                          '${n(CustomerStatus.prospek)}',
                          warna: warnaPerhatian,
                        ),
                        Angka(
                          'Potensi/bln',
                          rupiah(
                            list.fold<num>(0, (a, c) => a + c.potensiOmzet),
                          ),
                        ),
                      ]),
                      itemCount: list.length,
                      itemBuilder: (_, i) => _BarisCustomer(
                        customer: list[i],
                        tombolPesan: tombolPesan,
                      ),
                    );
                  }
                  if (semua.isEmpty) {
                    return StatusKosong(
                      judul: 'Belum ada customer',
                      pesan: tombolPesan
                          ? 'Customer yang ditugaskan kepada Anda muncul di sini. Anda juga bisa menambah customer baru.'
                          : 'Tambahkan customer pertama untuk cabang ini.',
                      aksi: bisaTulis ? 'Tambah customer' : null,
                      onAksi: bisaTulis ? () => _tambah(context, ref) : null,
                    );
                  }
                  return StatusKosong(
                    judul: 'Tidak ada yang cocok',
                    pesan: 'Tidak ada customer yang sesuai dengan pencarian atau filter.',
                    aksi: 'Hapus pencarian dan filter',
                    onAksi: ref.read(filterProvider.notifier).reset,
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BarisCustomer extends StatelessWidget {
  const _BarisCustomer({required this.customer, required this.tombolPesan});
  final Customer customer;
  final bool tombolPesan;

  @override
  Widget build(BuildContext context) {
    final c = customer;
    final t = Theme.of(context).textTheme;
    return KartuBaris(
      leading: AvatarInisial(nama: c.nama, warna: warnaStatus(c.status)),
      judul: c.nama,
      sub: '${c.kategori.label} · ${c.kecamatan ?? 'Kecamatan belum diisi'}',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              LabelStatus(c.status.label, warnaStatus(c.status)),
              const SizedBox(height: 2),
              Text('${rupiah(c.potensiOmzet)}/bln', style: t.bodySmall),
            ],
          ),
          if (tombolPesan)
            IconButton(
              tooltip: 'Buat pesanan',
              icon: const Icon(Icons.add_shopping_cart_outlined),
              onPressed: () => Navigator.of(context).push<bool>(
                MaterialPageRoute(builder: (_) => PesananForm(customer: c)),
              ),
            ),
        ],
      ),
      onTap: () => tampilkanDetailCustomer(context, c),
    );
  }
}
