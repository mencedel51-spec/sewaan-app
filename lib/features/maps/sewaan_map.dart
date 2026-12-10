// SEWAAN — Widget peta (OpenStreetMap + flutter_map).
// Menampilkan pin mitra/pelanggan + atribusi OSM yang wajib terlihat.
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../app/constants.dart';
import 'map_config.dart';

class SewaanMap extends StatelessWidget {
  const SewaanMap({
    super.key,
    required this.center,
    this.markers = const [],
    this.zoom = SewaanMapConfig.initialZoom,
    this.onTap,
    this.mapController,
  });

  final LatLng center;
  final List<Marker> markers;
  final double zoom;
  final void Function(LatLng point)? onTap;
  final MapController? mapController;

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
      mapController: mapController,
      options: MapOptions(
        initialCenter: center,
        initialZoom: zoom,
        minZoom: SewaanMapConfig.minZoom,
        maxZoom: SewaanMapConfig.maxZoom,
        onTap: onTap == null ? null : (_, point) => onTap!(point),
      ),
      children: [
        TileLayer(
          urlTemplate: SewaanMapConfig.tileUrl,
          userAgentPackageName: SewaanMapConfig.userAgent,
        ),
        MarkerLayer(markers: markers),
        RichAttributionWidget(
          attributions: [
            TextSourceAttribution(SewaanConstants.osmAttribution, onTap: () {}),
          ],
        ),
      ],
    );
  }
}

/// Pin mitra: lingkaran emerald dengan ikon orang.
Marker partnerMarker({required LatLng point, required String label}) {
  return Marker(
    point: point,
    width: 48,
    height: 48,
    child: const Icon(Icons.location_on, color: Color(0xFF006B4F), size: 44),
  );
}

/// Pin rumah pelanggan: ikon rumah emerald (untuk peta pin lokasi di
/// detail pesanan mitra).
Marker homeMarker({required LatLng point, required String label}) {
  return Marker(
    point: point,
    width: 48,
    height: 48,
    child: const Icon(Icons.home, color: Color(0xFF006B4F), size: 44),
  );
}
