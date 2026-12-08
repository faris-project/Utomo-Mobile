import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';

Set<T> _balik<T>(Set<T> s, T v) =>
    s.contains(v) ? ({...s}..remove(v)) : {...s, v};

int _jumlahAktif(CustomerFilter f) =>
    f.kategori.length + f.status.length + (f.kecamatan == null ? 0 : 1);

/// Satu baris: kolom cari, tombol Filter, dan tombol aksi opsional. Filter terpasang tampil
/// sebagai chip hanya bila ada, jadi baris kedua tidak memakan tempat saat kosong.
class FilterBar extends ConsumerStatefulWidget {
  const FilterBar({super.key, this.aksi});

  /// Tombol di ujung kanan, misalnya tambah customer.
  final Widget? aksi;

  @override
  ConsumerState<FilterBar> createState() => _FilterBarState();
}

class _FilterBarState extends ConsumerState<FilterBar> {
  late final _cari = TextEditingController(
    text: ref.read(filterProvider).query,
  );

  Timer? _tunda;

  @override
  void dispose() {
    _tunda?.cancel();
    _cari.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final f = ref.watch(filterProvider);
    final n = ref.read(filterProvider.notifier);
    ref.listen(filterProvider, (_, baru) {
      if (baru.query != _cari.text) {
        // Perubahan dari luar (mis. Reset) membatalkan ketikan yang belum diterapkan.
        _tunda?.cancel();
        _cari.text = baru.query;
      }
    });

    final chip = <Widget>[
      for (final k in f.kategori)
        InputChip(
          label: Text(k.label),
          onDeleted: () => n.set(f.copyWith(kategori: _balik(f.kategori, k))),
        ),
      for (final s in f.status)
        InputChip(
          label: Text(s.label),
          onDeleted: () => n.set(f.copyWith(status: _balik(f.status, s))),
        ),
      if (f.kecamatan != null)
        InputChip(
          label: Text('Kec. ${f.kecamatan}'),
          onDeleted: () => n.set(f.copyWith(kecamatan: null)),
        ),
    ];

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _cari,
                  textInputAction: TextInputAction.search,
                  decoration: const InputDecoration(
                    hintText: 'Cari nama customer',
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (v) {
                    _tunda?.cancel();
                    _tunda = Timer(
                      const Duration(milliseconds: 250),
                      () => n.set(ref.read(filterProvider).copyWith(query: v)),
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              const FilterTombol(),
              if (widget.aksi != null) ...[
                const SizedBox(width: 8),
                widget.aksi!,
              ],
            ],
          ),
          if (chip.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(spacing: 6, runSpacing: 6, children: chip),
            ),
        ],
      ),
    );
  }
}

/// Tombol "Filter" yang membuka lembar pilihan kategori dan status.
class FilterTombol extends ConsumerWidget {
  const FilterTombol({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final aktif = _jumlahAktif(ref.watch(filterProvider));
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(backgroundColor: Colors.white),
      onPressed: () => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (_) => const _LembarFilter(),
      ),
      icon: const Icon(Icons.tune, size: 18),
      label: Text(aktif == 0 ? 'Filter' : 'Filter ($aktif)'),
    );
  }
}

class _LembarFilter extends ConsumerWidget {
  const _LembarFilter();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(filterProvider);
    final n = ref.read(filterProvider.notifier);
    final t = Theme.of(context).textTheme;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text('Filter', style: t.titleMedium)),
                if (_jumlahAktif(f) > 0)
                  TextButton(
                    onPressed: () => n.set(CustomerFilter(query: f.query)),
                    child: const Text('Reset'),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text('Kategori', style: t.labelMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final k in Kategori.values)
                  FilterChip(
                    label: Text(k.label),
                    selected: f.kategori.contains(k),
                    onSelected: (_) =>
                        n.set(f.copyWith(kategori: _balik(f.kategori, k))),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Text('Status', style: t.labelMedium),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in CustomerStatus.values)
                  FilterChip(
                    label: Text(s.label),
                    selected: f.status.contains(s),
                    onSelected: (_) =>
                        n.set(f.copyWith(status: _balik(f.status, s))),
                  ),
              ],
            ),
            if (f.kecamatan != null) ...[
              const SizedBox(height: 16),
              Text('Kecamatan', style: t.labelMedium),
              const SizedBox(height: 6),
              InputChip(
                label: Text('Kec. ${f.kecamatan}'),
                onDeleted: () => n.set(f.copyWith(kecamatan: null)),
              ),
            ],
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Selesai'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
