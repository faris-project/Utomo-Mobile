import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../models/models.dart';
import '../providers.dart';
import 'analisa_page.dart';
import 'customer_page.dart';
import 'peta_page.dart';
import 'pesanan_list.dart';
import 'sales_page.dart';

class NavIndex extends Notifier<int> {
  @override
  int build() => 0;
  void go(int i) => state = i;
}

final navIndexProvider = NotifierProvider<NavIndex, int>(NavIndex.new);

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
    final petaMenu = _Menu('Peta', Icons.map_outlined, () => const PetaPage());
    final menus = profile.role == UserRole.sales
        ? <_Menu>[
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
            if (profile.role.bisaAnalisa) ...[
              _Menu(
                'Analisa',
                Icons.insights_outlined,
                () => const AnalisaPage(),
              ),
              _Menu('Sales', Icons.groups_outlined, () => const SalesPage()),
            ],
          ];
    final index = ref.watch(navIndexProvider).clamp(0, menus.length - 1);
    final lebar = MediaQuery.sizeOf(context).width >= 600;

    final appBar = AppBar(
      title: Text(menus[index].label),
      actions: [
        if (!AppConfig.useSupabase)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Chip(
              label: Text('DEMO'),
              visualDensity: VisualDensity.compact,
            ),
          ),
        PopupMenuButton<String>(
          tooltip: 'Akun',
          icon: const Icon(Icons.account_circle_outlined),
          onSelected: (v) {
            if (v == 'keluar') {
              ref.read(navIndexProvider.notifier).go(0);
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
                  ],
                ),
              ),
            ),
            const PopupMenuItem(value: 'keluar', child: Text('Keluar')),
          ],
        ),
      ],
    );

    final body = KeyedSubtree(
      key: ValueKey(menus[index].label),
      child: menus[index].page(),
    );

    if (lebar) {
      return Scaffold(
        appBar: appBar,
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: index,
              labelType: NavigationRailLabelType.all,
              onDestinationSelected: ref.read(navIndexProvider.notifier).go,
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
        onDestinationSelected: ref.read(navIndexProvider.notifier).go,
        destinations: [
          for (final m in menus)
            NavigationDestination(icon: Icon(m.icon), label: m.label),
        ],
      ),
    );
  }
}
