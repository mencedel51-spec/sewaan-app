// SEWAAN - Pemilih lokasi layanan saat mitra mendaftar.
// Mitra menandai titik di peta (ketuk) atau menekan "Gunakan lokasi saya"
// (GPS, izin lokasi Android). Lokasi ini dipakai untuk pin perkiraan di
// peta mitra terverifikasi, hitung jarak ke konsumen, dan pelacakan live.
// PRIVASI: yang tampil ke konsumen HANYA pin perkiraan (koordinat
// dibulatkan di tampilan publik), BUKAN alamat rumah persis. Alamat lengkap
// baru terlihat setelah konsumen memesan ke mitra itu.
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import 'live_location_service.dart';
import 'sewaan_map.dart';

/// Pusat peta awal (Yogyakarta) bila GPS belum tersedia. Titik ini hanya
/// tampilan awal; lokasi layanan yang disimpan adalah pin yang dipilih mitra.
const LatLng sewanMapCenter = LatLng(-7.7956, 110.3695);

class ServiceLocationPicker extends StatefulWidget {
  const ServiceLocationPicker({
    super.key,
    this.initialLat,
    this.initialLng,
    this.onChanged,
  });

  final double? initialLat;
  final double? initialLng;
  final ValueChanged<LatLng>? onChanged;

  @override
  State<ServiceLocationPicker> createState() => _ServiceLocationPickerState();
}

class _ServiceLocationPickerState extends State<ServiceLocationPicker> {
  final LiveLocationService _locations = LiveLocationService();
  LatLng? _selected;
  bool _loadingGps = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialLat != null && widget.initialLng != null) {
      _selected = LatLng(widget.initialLat!, widget.initialLng!);
    }
  }

  @override
  void dispose() {
    _locations.dispose();
    super.dispose();
  }

  void _pick(LatLng point) {
    setState(() {
      _selected = point;
      _error = null;
    });
    widget.onChanged?.call(point);
  }

  Future<void> _useMyLocation() async {
    setState(() {
      _loadingGps = true;
      _error = null;
    });
    try {
      final position = await _locations.currentPosition();
      _pick(LatLng(position.latitude, position.longitude));
    } on LocationPermissionException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(
        () => _error =
            'Tidak bisa mendapatkan lokasi. Periksa GPS lalu coba lagi.',
      );
    } finally {
      if (mounted) setState(() => _loadingGps = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final center = _selected ?? sewanMapCenter;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Lokasi layanan',
          style: TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        const Text(
          'Tandai titik layanan Anda di peta, atau gunakan lokasi Anda saat ini.',
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 220,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: SewaanMap(
              center: center,
              markers: _selected == null
                  ? const []
                  : [partnerMarker(point: _selected!, label: 'Lokasi layanan')],
              onTap: _pick,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _loadingGps ? null : _useMyLocation,
                icon: _loadingGps
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.my_location),
                label: const Text('Gunakan lokasi saya'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _selected == null
                    ? 'Belum ada titik dipilih.'
                    : 'Titik dipilih: ${_selected!.latitude.toStringAsFixed(5)}, ${_selected!.longitude.toStringAsFixed(5)}',
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: Colors.red)),
        ],
        const SizedBox(height: 8),
        const Text(
          'Privasi: pelanggan hanya melihat pin perkiraan dan jarak, bukan alamat persis Anda. Alamat lengkap baru terlihat setelah ada pesanan.',
          style: TextStyle(fontSize: 12, color: Colors.black54),
        ),
      ],
    );
  }
}
