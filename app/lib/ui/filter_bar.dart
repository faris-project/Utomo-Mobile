import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'theme.dart';

/// Filter kategori, status, dan kecamatan — dipakai peta dan daftar customer.
class FilterBar extends ConsumerWidget {
  const FilterBar({super.key, this.cari = true});
  final bool cari;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(filterProvider);
    final n = ref.read(filterProvider.notifier);

    Set<T> toggle<T>(Set<T> s, T v) => s.contains(v) ? ({...s}..remove(v)) : {...s, v};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (cari)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: TextField(
              decoration: const InputDecoration(
                hintText: 'Cari nama customer',
                prefixIcon: Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => n.set(f.copyWith(query: v)),
            ),
          ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final k in Kategori.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    avatar: CircleAvatar(backgroundColor: warnaKategori(k), radius: 6),
                    label: Text(k.label),
                    selected: f.kategori.contains(k),
                    onSelected: (_) => n.set(f.copyWith(kategori: toggle(f.kategori, k))),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final s in CustomerStatus.values)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: FilterChip(
                    label: Text(s.label),
                    selected: f.status.contains(s),
                    onSelected: (_) => n.set(f.copyWith(status: toggle(f.status, s))),
                  ),
                ),
              if (f.kecamatan != null)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: InputChip(
                    label: Text('Kec. ${f.kecamatan}'),
                    onDeleted: () => n.set(f.copyWith(kecamatan: null)),
                  ),
                ),
              if (!f.kosong)
                TextButton(onPressed: n.reset, child: const Text('Reset')),
            ],
          ),
        ),
      ],
    );
  }
}
