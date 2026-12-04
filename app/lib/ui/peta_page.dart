import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../models/models.dart';
import '../providers.dart';
import 'customer_detail.dart';
import 'filter_bar.dart';
import 'komponen.dart';
import 'theme.dart';

class PetaPage extends ConsumerWidget {
  const PetaPage({super.key});

  // Pusat awal: Purbalingga. Nantinya per cabang.
  static const _pusat = LatLng(-7.37, 109.36);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(customersTerfilterProvider);

    return data.when(
      loading: () => const Center(child: Text('Memuat titik customer…')),
      error: (e, _) => StatusError(
        apa: 'peta customer',
        error: e,
        onCoba: () => ref.invalidate(customersProvider),
      ),
      data: (list) {
        final titik = list.where((c) => c.lokasi != null).toList();
        return Stack(
          children: [
            FlutterMap(
              options: const MapOptions(
                initialCenter: _pusat,
                initialZoom: 11,
                minZoom: 5,
                maxZoom: 18,
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'id.utomodeck.utomo_mobile',
                ),
                MarkerClusterLayerWidget(
                  options: MarkerClusterLayerOptions(
                    maxClusterRadius: 55,
                    size: const Size(42, 42),
                    markers: [
                      for (final c in titik)
                        Marker(
                          point: c.lokasi!,
                          width: 44,
                          height: 44,
                          child: Semantics(
                            button: true,
                            label:
                                '${c.nama}, ${c.kategori.label}, ${c.status.label}',
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => tampilkanDetailCustomer(context, c),
                              child: Center(child: _Pin(customer: c)),
                            ),
                          ),
                        ),
                    ],
                    builder: (context, markers) => Container(
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primary,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 2),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '${markers.length}',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
                const RichAttributionWidget(
                  attributions: [
                    TextSourceAttribution('© OpenStreetMap contributors'),
                  ],
                ),
              ],
            ),
            Positioned(
              left: 12,
              top: 12,
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Text(
                    '${titik.length} titik · ${list.length - titik.length} tanpa lokasi',
                  ),
                ),
              ),
            ),
            const Positioned(right: 12, top: 12, child: FilterTombol()),
            const Positioned(left: 12, bottom: 12, child: _Legenda()),
          ],
        );
      },
    );
  }
}

/// Pin: warna = status customer, huruf = kategori. Warna dan huruf dijelaskan di legenda.
class _Pin extends StatelessWidget {
  const _Pin({required this.customer});
  final Customer customer;

  @override
  Widget build(BuildContext context) {
    final huruf = singkatKategori(customer.kategori);
    return Container(
      width: 30,
      height: 30,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: warnaStatus(customer.status),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 2),
      ),
      child: Text(
        huruf,
        style: TextStyle(
          color: Colors.white,
          fontSize: huruf.length > 1 ? 10 : 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _Legenda extends StatefulWidget {
  const _Legenda();

  @override
  State<_Legenda> createState() => _LegendaState();
}

class _LegendaState extends State<_Legenda> {
  bool _buka = false;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextButton.icon(
              onPressed: () => setState(() => _buka = !_buka),
              icon: Icon(
                _buka ? Icons.expand_more : Icons.expand_less,
                size: 18,
              ),
              label: const Text('Legenda'),
            ),
            if (_buka)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Warna: status', style: t.labelMedium),
                    const SizedBox(height: 4),
                    for (final s in CustomerStatus.values)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        child: LabelStatus(s.label, warnaStatus(s)),
                      ),
                    const SizedBox(height: 8),
                    Text('Huruf: kategori', style: t.labelMedium),
                    const SizedBox(height: 4),
                    for (final k in Kategori.values)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 1),
                        child: Text(
                          '${singkatKategori(k)}  ${k.label}',
                          style: t.bodySmall?.copyWith(color: Colors.black87),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
