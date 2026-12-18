// SEWAAN - Kartu lokasi mitra di halaman detail mitra (konsumen).
// Pin yang tampil adalah pin PERKIRAAN (koordinat publik dibulatkan),
// BUKAN titik persis. Alamat lengkap baru terlihat setelah konsumen
// memesan ke mitra itu. Jarak dihitung dari lokasi konsumen (GPS, izin
// lokasi) bila konsumen menekan tombol; tanpa GPS hanya pin yang tampil.
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'live_location_service.dart';
import 'sewaan_map.dart';

class PartnerLocationCard extends StatefulWidget {
  const PartnerLocationCard({
    super.key,
    required this.name,
    this.lat,
    this.lng,
  });

  final String name;
  final double? lat;
  final double? lng;

  @override
  State<PartnerLocationCard> createState() => _PartnerLocationCardState();
}

class _PartnerLocationCardState extends State<PartnerLocationCard> {
  final LiveLocationService _service = LiveLocationService();
  bool _busy = false;
  String? _distanceText;
  String? _error;

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  Future<void> _measure() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final position = await _service.currentPosition();
      final km = LiveLocationService.distanceKm(
        LatLng(position.latitude, position.longitude),
        LatLng(widget.lat!, widget.lng!),
      );
      if (!mounted) return;
      setState(
        () => _distanceText =
            'Sekitar ${LiveLocationService.formatDistanceKm(km)} dari Anda (perkiraan).',
      );
    } on LocationPermissionException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
      setState(
        () =>
            _error = 'Tidak bisa menghitung jarak. Periksa GPS lalu coba lagi.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.lat == null || widget.lng == null) {
      return const Card(
        margin: EdgeInsets.only(bottom: 12),
        child: Padding(
          padding: EdgeInsets.all(12),
          child: Text('Mitra ini belum menandai lokasi layanannya.'),
        ),
      );
    }
    final point = LatLng(widget.lat!, widget.lng!);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.location_on, color: Colors.teal),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Lokasi ${widget.name}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 180,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SewaanMap(
                  center: point,
                  markers: [partnerMarker(point: point, label: widget.name)],
                ),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Pin perkiraan \u2014 bukan titik persis. Alamat lengkap baru terlihat setelah Anda memesan ke mitra ini.',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 8),
            if (_distanceText != null) Text(_distanceText!),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Colors.red)),
            OutlinedButton.icon(
              onPressed: _busy ? null : _measure,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location),
              label: const Text('Hitung jarak dari lokasi saya'),
            ),
          ],
        ),
      ),
    );
  }
}
