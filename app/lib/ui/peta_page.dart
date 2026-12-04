import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../providers.dart';
import 'customer_detail.dart';
import 'filter_bar.dart';
import 'theme.dart';

class PetaPage extends ConsumerWidget {
  const PetaPage({super.key});

  // Pusat awal: Purbalingga. Nantinya per cabang.
  static const _pusat = LatLng(-7.37, 109.36);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(customersTerfilterProvider);

    return Column(children: [
      const FilterBar(cari: false),
      Expanded(
        child: data.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Center(child: Text('Gagal memuat customer: $e')),
          data: (list) {
            final titik = list.where((c) => c.lokasi != null).toList();
            return Stack(children: [
              FlutterMap(
                options: const MapOptions(initialCenter: _pusat, initialZoom: 11, minZoom: 5, maxZoom: 18),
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
                            width: 30,
                            height: 30,
                            child: GestureDetector(
                              onTap: () => tampilkanDetailCustomer(context, c),
                              child: _Pin(warna: warnaKategori(c.kategori), tanda: warnaStatus(c.status)),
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
                        child: Text('${markers.length}',
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ),
                  const RichAttributionWidget(attributions: [
                    TextSourceAttribution('© OpenStreetMap contributors'),
                  ]),
                ],
              ),
              Positioned(
                left: 12,
                top: 12,
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    child: Text('${titik.length} titik · ${list.length - titik.length} tanpa lokasi'),
                  ),
                ),
              ),
            ]);
          },
        ),
      ),
    ]);
  }
}

/// Pin berwarna kategori; cincin kecil di sudut = warna status.
class _Pin extends StatelessWidget {
  const _Pin({required this.warna, required this.tanda});
  final Color warna;
  final Color tanda;

  @override
  Widget build(BuildContext context) => Stack(alignment: Alignment.center, children: [
        Icon(Icons.location_on, color: warna, size: 30, shadows: const [Shadow(blurRadius: 3, color: Colors.black38)]),
        Positioned(
          top: 5,
          child: Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: tanda, shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 1.5)),
          ),
        ),
      ]);
}
