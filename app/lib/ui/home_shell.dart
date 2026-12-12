import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../models/models.dart';
import '../providers.dart';
import 'analisa_page.dart';
import 'beranda_page.dart';
import 'customer_page.dart';
import 'cuti_page.dart';
import 'karyawan_page.dart';
import 'keamanan_akun.dart';
import 'kelola_page.dart';
import 'profil_page.dart';
import 'pengiriman_page.dart';
import 'pesanan_list.dart';
import 'stok_page.dart';
import 'komponen.dart' show Muncul;
import 'theme.dart';

/// Menu yang sedang aktif, dikenali dari labelnya supaya halaman lain bisa pindah menu tanpa tahu urutan.
class NavMenu extends Notifier<String> {
  @override
  String build() => 'Beranda';
  void go(String label) {
    // Pencarian dan sub-tab Retensi tidak ikut terbawa setelah meninggalkan Customer.
    if (state == 'Customer' && label != state) {
      ref.invalidate(filterProvider);
      ref.invalidate(tampilanCustomerProvider);
    }
    state = label;
  }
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
    final menuDasar = profile.role == UserRole.hr
        ? <_Menu>[
            _Menu('Beranda', Icons.home_outlined, () => const BerandaHr()),
            _Menu('Karyawan', Icons.badge_outlined, () => const KaryawanPage()),
            _Menu(
              'Kehadiran',
              Icons.fact_check_outlined,
              () => const RekapKehadiranPage(),
            ),
            _Menu('Cuti', Icons.event_busy_outlined, () => const CutiPage()),
            _Menu(
              'Kebijakan',
              Icons.policy_outlined,
              () => const KebijakanHrPage(),
            ),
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
            if (profile.role.lihatCustomer)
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
    final menus = [
      ...menuDasar,
      if (punyaKelola(profile))
        _Menu(
          'Kelola',
          Icons.tune_outlined,
          () => KelolaPage(profile: profile),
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
      title: Row(
        children: [
          Image.asset('assets/logo/logo_tanda.png', height: 28),
          const SizedBox(width: 10),
          Flexible(
            child: Text(menus[index].label, overflow: TextOverflow.ellipsis),
          ),
        ],
      ),
      actions: [
        PopupMenuButton<String>(
          tooltip: 'Akun',
          icon: const Icon(Icons.account_circle_outlined),
          onSelected: (v) {
            if (v == 'profil') {
              Navigator.of(context).push<void>(
                MaterialPageRoute(builder: (_) => const ProfilSayaPage()),
              );
            } else if (v == 'cuti') {
              Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Cuti dan izin')),
                    body: const CutiPage(),
                  ),
                ),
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
            _itemAkun('profil', Icons.person_outline, 'Profil saya'),
            if (profile.role != UserRole.hr)
              _itemAkun(
                'cuti',
                Icons.event_available_outlined,
                'Cuti dan izin',
              ),
            const PopupMenuDivider(),
            _itemAkun('keluar', Icons.logout, 'Keluar'),
          ],
        ),
      ],
    );

    // Halaman baru muncul memudar saat pindah menu; satu anak saja, tanpa AnimatedSwitcher.
    final body = KeyedSubtree(
      key: ValueKey(aktif),
      child: Muncul(child: menus[index].page()),
    );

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
      bottomNavigationBar: menus.length <= _maksTabBawah
          ? NavigationBar(
              selectedIndex: index,
              onDestinationSelected: pilih,
              destinations: [
                for (final m in menus)
                  NavigationDestination(icon: Icon(m.icon), label: m.label),
              ],
            )
          : _BarBawahLainnya(menus: menus, index: index, pilih: pilih),
    );
  }
}

/// Lebih dari lima tujuan tidak muat di bar bawah ponsel: empat pertama tampil, sisanya di
/// lembar "Lainnya" supaya label tetap terbaca dan target sentuh tetap 44 px.
const _maksTabBawah = 5;

class _BarBawahLainnya extends StatelessWidget {
  const _BarBawahLainnya({
    required this.menus,
    required this.index,
    required this.pilih,
  });
  final List<_Menu> menus;
  final int index;
  final void Function(int) pilih;

  @override
  Widget build(BuildContext context) {
    const langsung = _maksTabBawah - 1;
    return NavigationBar(
      selectedIndex: index < langsung ? index : langsung,
      onDestinationSelected: (i) {
        if (i < langsung) {
          pilih(i);
          return;
        }
        showModalBottomSheet<void>(
          context: context,
          builder: (sheet) => SafeArea(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var m = langsung; m < menus.length; m++)
                  ListTile(
                    leading: Icon(menus[m].icon),
                    title: Text(menus[m].label),
                    selected: m == index,
                    onTap: () {
                      Navigator.pop(sheet);
                      pilih(m);
                    },
                  ),
              ],
            ),
          ),
        );
      },
      destinations: [
        for (var m = 0; m < langsung; m++)
          NavigationDestination(
            icon: Icon(menus[m].icon),
            label: menus[m].label,
          ),
        NavigationDestination(
          icon: Icon(index >= langsung ? menus[index].icon : Icons.more_horiz),
          label: index >= langsung ? menus[index].label : 'Lainnya',
        ),
      ],
    );
  }
}

PopupMenuItem<String> _itemAkun(String nilai, IconData ikon, String teks) =>
    PopupMenuItem(
      value: nilai,
      child: Row(
        children: [
          Icon(ikon, size: 20, color: warnaNetral),
          const SizedBox(width: 12),
          Flexible(child: Text(teks, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );
