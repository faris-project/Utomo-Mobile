import 'dart:async';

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

class PetaPage extends ConsumerStatefulWidget {
  const PetaPage({super.key});

  @override
  ConsumerState<PetaPage> createState() => _PetaPageState();
}

class _PetaPageState extends ConsumerState<PetaPage> {
  // Marker dibuat ulang hanya kalau daftar customer berubah (filter/data),
  // bukan tiap build.
  List<Customer>? _sumber;
  CustomerFilter? _filterAktif;
  List<Customer> _titik = const [];
  List<Marker> _marker = const [];

  final _controller = MapController();
  Timer? _tunda;

  @override
  void dispose() {
    _tunda?.cancel();
    super.dispose();
  }

  /// Laporkan area layar ke provider setelah kamera diam sebentar.
  void _laporArea({bool segera = false}) {
    _tunda?.cancel();
    void kirim() {
      final b = _controller.camera.visibleBounds;
      ref.read(areaPetaProvider.notifier).lihat(b.southWest, b.northEast);
    }

    if (segera) {
      kirim();
    } else {
      _tunda = Timer(const Duration(milliseconds: 350), kirim);
    }
  }

  void _zoom(double delta) {
    final c = _controller.camera;
    _controller.move(c.center, (c.zoom + delta).clamp(9, 17));
  }

  void _siapkan(List<Customer> list, CustomerFilter f) {
    if (identical(list, _sumber) && identical(f, _filterAktif)) return;
    _sumber = list;
    _filterAktif = f;
    _titik = list.where((c) => c.lokasi != null && f.cocok(c)).toList();
    _marker = [
      for (final c in _titik)
        Marker(
          point: c.lokasi!,
          width: 36,
          height: 36,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => tampilkanDetailCustomer(context, c),
            child: Center(child: _Titik(warna: warnaStatus(c.status))),
          ),
        ),
    ];
  }

  // Pusat awal: Purbalingga. Nantinya per cabang.
  static const _pusat = LatLng(-7.37, 109.36);

  // Peta dikunci di sekitar cabang supaya tidak memuat petak yang tidak dipakai.
  static final _batas = LatLngBounds(
    const LatLng(-7.75, 108.95),
    const LatLng(-7.0, 109.75),
  );

  @override
  Widget build(BuildContext context) {
    final raw = ref.watch(customersPetaProvider);
    final filter = ref.watch(filterProvider);
    final list = raw.value;
    if (list == null && raw.hasError) {
      return StatusError(
        apa: 'peta customer',
        error: raw.error!,
        onCoba: () => ref.invalidate(customersPetaProvider),
      );
    }
    if (list != null) _siapkan(list, filter);
    final titik = _titik;

    return Stack(
      children: [
        FlutterMap(
          mapController: _controller,
          options: MapOptions(
            onMapReady: () => _laporArea(segera: true),
            onPositionChanged: (_, _) => _laporArea(),
            initialCenter: _pusat,
            initialZoom: 11,
            minZoom: 9,
            maxZoom: 17,
            cameraConstraint: CameraConstraint.contain(bounds: _batas),
            // Tanpa rotasi. Roda mouse wajib ada untuk PC.
            interactionOptions: const InteractionOptions(
              flags:
                  InteractiveFlag.drag |
                  InteractiveFlag.pinchZoom |
                  InteractiveFlag.doubleTapZoom |
                  InteractiveFlag.scrollWheelZoom,
            ),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'id.utomodeck.utomo_mobile',
              keepBuffer: 1,
              panBuffer: 0,
            ),
            MarkerClusterLayerWidget(
              options: MarkerClusterLayerOptions(
                maxClusterRadius: 60,
                size: const Size(40, 40),
                disableClusteringAtZoom: 16,
                spiderfyCluster: false,
                showPolygon: false,
                animationsOptions: const AnimationsOptions(
                  zoom: Duration.zero,
                  fitBound: Duration.zero,
                  centerMarker: Duration.zero,
                  spiderfy: Duration.zero,
                ),
                markers: _marker,
                builder: (context, markers) => DecoratedBox(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 2),
                  ),
                  child: Center(
                    child: Text(
                      '${markers.length}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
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
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Text(
                raw.isLoading
                    ? 'Memuat titik customer…'
                    : '${titik.length} titik di area ini',
              ),
            ),
          ),
        ),
        const Positioned(right: 12, top: 12, child: FilterTombol()),
        const Positioned(left: 12, bottom: 12, child: _Legenda()),
        Positioned(
          right: 12,
          bottom: 12,
          child: Card(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Perbesar',
                  icon: const Icon(Icons.add),
                  onPressed: () => _zoom(1),
                ),
                const SizedBox(width: 48, child: Divider(height: 1)),
                IconButton(
                  tooltip: 'Perkecil',
                  icon: const Icon(Icons.remove),
                  onPressed: () => _zoom(-1),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Titik customer: warna = status. Kategori dan rincian lain ada di lembar detail.
class _Titik extends StatelessWidget {
  const _Titik({required this.warna});
  final Color warna;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: warna,
      shape: BoxShape.circle,
      border: Border.all(color: Colors.white, width: 2),
    ),
    child: const SizedBox(width: 16, height: 16),
  );
}

class _Legenda extends StatelessWidget {
  const _Legenda();

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 220),
    child: Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (final s in CustomerStatus.values)
              LabelStatus(s.label, warnaStatus(s)),
          ],
        ),
      ),
    ),
  );
}
