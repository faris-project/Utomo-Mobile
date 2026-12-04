import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../models/models.dart';
import '../providers.dart';
import 'analisa_page.dart';
import 'beranda_page.dart';
import 'customer_page.dart';
import 'peta_page.dart';
import 'pengaturan_produk.dart';
import 'pesanan_list.dart';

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
    final aktif = ref.watch(navMenuProvider);
    final berandaMenu = _Menu(
      'Beranda',
      Icons.home_outlined,
      () => BerandaPage(profile: profile),
    );
    final petaMenu = _Menu('Peta', Icons.map_outlined, () => const PetaPage());
    final menus = profile.role == UserRole.sales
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
            petaMenu,
          ]
        : <_Menu>[
            berandaMenu,
            petaMenu,
            _Menu(
              'Customer',
              Icons.storefront_outlined,
              () => const CustomerPage(),
            ),
            _Menu(
              'Pesanan',
              Icons.receipt_long_outlined,
              () => PesananList(
                statusAwal: profile.role.bisaMenyetujui
                    ? PesananStatus.diajukan
                    : null,
              ),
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
            if (profile.role.bisaAtur)
              const PopupMenuItem(
                value: 'produk',
                child: Text('Pengaturan produk'),
              ),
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

/// Peta dibuat saat pertama dibuka lalu dipertahankan (disembunyikan, bukan
/// dibuang) supaya pindah tab tidak membangun ulang peta dan kameranya.
class _KontenMenu extends StatefulWidget {
  const _KontenMenu({
    required this.petaAktif,
    required this.peta,
    required this.lain,
  });
  final bool petaAktif;
  final Widget Function() peta;
  final Widget Function() lain;

  @override
  State<_KontenMenu> createState() => _KontenMenuState();
}

class _KontenMenuState extends State<_KontenMenu> {
  bool _petaPernahDibuka = false;
  Widget? _peta;

  @override
  Widget build(BuildContext context) {
    if (widget.petaAktif) _petaPernahDibuka = true;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (_petaPernahDibuka)
          Offstage(
            key: const ValueKey('peta'),
            offstage: !widget.petaAktif,
            child: TickerMode(
              enabled: widget.petaAktif,
              child: _peta ??= widget.peta(),
            ),
          ),
        if (!widget.petaAktif)
          KeyedSubtree(key: const ValueKey('lain'), child: widget.lain()),
      ],
    );
  }
}
