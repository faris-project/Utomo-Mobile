import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import '../models/models.dart';
import '../providers.dart';
import 'analisa_page.dart';
import 'customer_page.dart';
import 'peta_page.dart';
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
  final Widget page;
}

class HomeShell extends ConsumerWidget {
  const HomeShell({super.key, required this.profile});
  final Profile profile;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menus = <_Menu>[
      const _Menu('Peta', Icons.map_outlined, PetaPage()),
      const _Menu('Customer', Icons.storefront_outlined, CustomerPage()),
      if (profile.role.bisaAnalisa) ...const [
        _Menu('Analisa', Icons.insights_outlined, AnalisaPage()),
        _Menu('Sales', Icons.groups_outlined, SalesPage()),
      ],
    ];
    final index = ref.watch(navIndexProvider).clamp(0, menus.length - 1);
    final lebar = MediaQuery.sizeOf(context).width >= 800;

    final appBar = AppBar(
      title: Text(AppConfig.namaPerusahaan, overflow: TextOverflow.ellipsis),
      actions: [
        if (!AppConfig.useSupabase)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Chip(label: Text('DEMO'), visualDensity: VisualDensity.compact),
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
            PopupMenuItem(enabled: false, child: Text('${profile.nama}\n${profile.role.label}')),
            const PopupMenuItem(value: 'keluar', child: Text('Keluar')),
          ],
        ),
      ],
    );

    final body = IndexedStack(index: index, children: [for (final m in menus) m.page]);

    if (lebar) {
      return Scaffold(
        appBar: appBar,
        body: Row(children: [
          NavigationRail(
            selectedIndex: index,
            labelType: NavigationRailLabelType.all,
            onDestinationSelected: ref.read(navIndexProvider.notifier).go,
            destinations: [
              for (final m in menus)
                NavigationRailDestination(icon: Icon(m.icon), label: Text(m.label)),
            ],
          ),
          const VerticalDivider(width: 1),
          Expanded(child: body),
        ]),
      );
    }
    return Scaffold(
      appBar: appBar,
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: ref.read(navIndexProvider.notifier).go,
        destinations: [
          for (final m in menus) NavigationDestination(icon: Icon(m.icon), label: m.label),
        ],
      ),
    );
  }
}
