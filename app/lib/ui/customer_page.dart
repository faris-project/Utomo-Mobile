import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import 'customer_detail.dart';
import 'customer_form.dart';
import 'filter_bar.dart';
import 'format.dart';
import 'theme.dart';

class CustomerPage extends ConsumerWidget {
  const CustomerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(customersTerfilterProvider);
    return Scaffold(
      body: Column(children: [
        const FilterBar(),
        Expanded(
          child: data.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Gagal memuat customer: $e')),
            data: (list) => list.isEmpty
                ? const Center(child: Text('Tidak ada customer yang cocok.'))
                : ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final c = list[i];
                      return ListTile(
                        leading: CircleAvatar(
                          backgroundColor: warnaKategori(c.kategori),
                          child: const Icon(Icons.storefront, color: Colors.white, size: 18),
                        ),
                        title: Text(c.nama, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text('${c.kategori.label} · ${c.kecamatan ?? 'kecamatan ?'}'),
                        trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                          Text(c.status.label, style: TextStyle(color: warnaStatus(c.status), fontWeight: FontWeight.w600)),
                          Text(rupiah(c.potensiOmzet), style: Theme.of(context).textTheme.bodySmall),
                        ]),
                        onTap: () => tampilkanDetailCustomer(context, c),
                      );
                    },
                  ),
          ),
        ),
      ]),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          final tersimpan = await Navigator.of(context).push<bool>(
            MaterialPageRoute(builder: (_) => const CustomerForm()),
          );
          if (tersimpan == true) ref.invalidate(customersProvider);
        },
        icon: const Icon(Icons.add),
        label: const Text('Customer'),
      ),
    );
  }
}
