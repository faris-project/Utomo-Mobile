import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../models/models.dart';
import '../providers.dart';
import 'analisa_page.dart';
import 'beranda_page.dart';
import 'customer_page.dart';
import 'gagal_kirim.dart';
import 'cuti_page.dart';
import 'karyawan_page.dart';
import 'keamanan_akun.dart';
import 'kelola_user.dart';
import 'profil_page.dart';
import 'pengaturan_produk.dart';
import 'pengiriman_page.dart';
import 'penugasan_tim.dart';
import 'pesanan_list.dart';
import 'referensi.dart';
import 'stok_page.dart';

/// Menu yang sedang aktif, dikenali dari labelnya supaya halaman lain bisa pindah menu tanpa tahu urutan.
class NavMenu extends Notifier<String> {
  @override
  String build() => 'Beranda';
  void go(String label) => state = label;
}

final navMenuProvider = NotifierProvider<NavMenu, String>(NavMenu.new);

class _Menu {
  const _Menu(this.label, this.icon, this.page);
  final String label;
  final IconData icon;
  final Widget Function() page;
}

class HomeShell extends ConsumerWidget {
  const HomeShell({super.key, required this.profile});
  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Sandi awal buatan admin wajib diganti sebelum app dipakai.
    ref.listen(harusGantiSandiProvider, (_, next) {
      if (next.value == true) {
        showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const DialogGantiSandi(wajib: true),
        );
      }
    });
    final aktif = ref.watch(navMenuProvider);
    final berandaMenu = _Menu(
      'Beranda',
      Icons.home_outlined,
      () => BerandaPage(profile: profile),
    );
    final menus = profile.role == UserRole.hr
        ? <_Menu>[
            _Menu('Beranda', Icons.home_outlined, () => const BerandaHr()),
            _Menu('Karyawan', Icons.badge_outlined, () => const KaryawanPage()),
            _Menu(
              'Kehadiran',
              Icons.fact_check_outlined,
              () => const RekapKehadiranPage(),
            ),
            _Menu('Cuti', Icons.event_busy_outlined, () => const CutiPage()),
          ]
        : profile.role == UserRole.sales
        ? <_Menu>[
            berandaMenu,
            _Menu(
              'Customer',
              Icons.storefront_outlined,
              () => const CustomerPage(tombolPesan: true),
            ),
            _Menu(
              'Pesanan',
              Icons.receipt_long_outlined,
              () => const PesananList(),
            ),
          ]
        : <_Menu>[
            berandaMenu,
            _Menu(
              'Customer',
              Icons.storefront_outlined,
              () => const CustomerPage(),
            ),
            if (profile.role.lihatStok)
              _Menu('Stok', Icons.inventory_2_outlined, () => const StokPage()),
            _Menu(
              'Pesanan',
              Icons.receipt_long_outlined,
              () => PesananList(
                statusAwal: profile.role.bisaMenyetujui
                    ? PesananStatus.diajukan
                    : null,
                perluSiapAwal:
                    !profile.role.bisaMenyetujui && profile.role.bisaSiapkan,
              ),
            ),
            if (profile.role.lihatPengiriman)
              _Menu(
                'Pengiriman',
                Icons.local_shipping_outlined,
                () => const PengirimanPage(),
              ),
            if (profile.role.bisaAnalisa)
              _Menu(
                'Analisa',
                Icons.insights_outlined,
                // 'Sales' dikenali sebagai alias: Analisa dibuka di tab Sales.
                () => AnalisaPage(tabAwal: aktif == 'Sales' ? 1 : 0),
              ),
          ];
    final index = menus
        .indexWhere(
          (m) => m.label == aktif || (aktif == 'Sales' && m.label == 'Analisa'),
        )
        .clamp(0, menus.length - 1);
    void pilih(int i) => ref.read(navMenuProvider.notifier).go(menus[i].label);
    final lebar = MediaQuery.sizeOf(context).width >= 600;

    final appBar = AppBar(
      title: Text(menus[index].label),
      actions: [
        PopupMenuButton<String>(
          tooltip: 'Akun',
          icon: const Icon(Icons.account_circle_outlined),
          onSelected: (v) {
            if (v == 'produk') {
              Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const PengaturanProduk()),
              );
            } else if (v == 'tim') {
              Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const PenugasanTimPage()),
              );
            } else if (v == 'profil') {
              Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const ProfilSayaPage()),
              );
            } else if (v == 'cuti' || v == 'rekap') {
              Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(
                      title: Text(
                        v == 'cuti' ? 'Cuti dan izin' : 'Rekap kehadiran',
                      ),
                    ),
                    body: v == 'cuti'
                        ? const CutiPage()
                        : const RekapKehadiranPage(),
                  ),
                ),
              );
            } else if (v == 'karyawan') {
              Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Data karyawan')),
                    body: const KaryawanPage(),
                  ),
                ),
              );
            } else if (v == 'batas') {
              aturBatasPulangDialog(context, ref, profile.cabangId!);
            } else if (v == 'user') {
              Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const KelolaUser()),
              );
            } else if (v == 'riwayatakun') {
              showDialog<void>(
                context: context,
                builder: (_) => const DialogRiwayatAkun(),
              );
            } else if (v == 'alasan') {
              showDialog<void>(
                context: context,
                builder: (_) => const DialogAlasanGagal(),
              );
            } else if (v == 'statuskerja') {
              showDialog<void>(
                context: context,
                builder: (_) => const DialogStatusKerja(),
              );
            } else if (v == 'keluar') {
              ref.read(navMenuProvider.notifier).go('Beranda');
              ref.read(sessionProvider.notifier).logout();
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              enabled: false,
              child: DefaultTextStyle.merge(
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      profile.nama,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    Text(profile.role.label),
                    Text(
                      AppConfig.namaPerusahaan,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (!AppConfig.useSupabase)
                      Text(
                        'Mode demo: data tiruan',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
            ),
            const PopupMenuItem(value: 'profil', child: Text('Profil saya')),
            if (profile.role != UserRole.hr)
              const PopupMenuItem(value: 'cuti', child: Text('Cuti dan izin')),
            if (bisaPutusCuti(profile.role))
              const PopupMenuItem(
                value: 'rekap',
                child: Text('Rekap kehadiran'),
              ),
            if (profile.role == UserRole.owner)
              const PopupMenuItem(
                value: 'karyawan',
                child: Text('Data karyawan'),
              ),
            if (profile.role.bisaAtur)
              PopupMenuItem(
                value: 'produk',
                child: Text(
                  profile.role.bisaAturSku
                      ? 'Pengaturan produk'
                      : 'Harga cabang',
                ),
              ),
            if (profile.role.bisaAtur)
              const PopupMenuItem(value: 'tim', child: Text('Tim sales')),
            if (profile.role == UserRole.branchManager &&
                profile.cabangId != null)
              const PopupMenuItem(
                value: 'batas',
                child: Text('Batas jawab pulang'),
              ),
            if (profile.role == UserRole.owner || profile.role == UserRole.hr)
              const PopupMenuItem(
                value: 'riwayatakun',
                child: Text('Riwayat akun'),
              ),
            if (profile.role == UserRole.owner)
              const PopupMenuItem(
                value: 'alasan',
                child: Text('Alasan gagal kirim'),
              ),
            if (profile.role == UserRole.owner ||
                (profile.role == UserRole.hr && profile.cabangId == null))
              const PopupMenuItem(
                value: 'statuskerja',
                child: Text('Status kerja'),
              ),
            if (profile.role.bisaKelolaUser)
              const PopupMenuItem(value: 'user', child: Text('Kelola user')),
            const PopupMenuItem(value: 'keluar', child: Text('Keluar')),
          ],
        ),
      ],
    );

    final body = KeyedSubtree(key: ValueKey(aktif), child: menus[index].page());

    if (lebar) {
      return Scaffold(
        appBar: appBar,
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: index,
              labelType: NavigationRailLabelType.all,
              onDestinationSelected: pilih,
              destinations: [
                for (final m in menus)
                  NavigationRailDestination(
                    icon: Icon(m.icon),
                    label: Text(m.label),
                  ),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: appBar,
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: pilih,
        destinations: [
          for (final m in menus)
            NavigationDestination(icon: Icon(m.icon), label: m.label),
        ],
      ),
    );
  }
}
