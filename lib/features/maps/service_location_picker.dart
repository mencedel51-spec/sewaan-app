// SEWAAN - Pemilih lokasi layanan saat mitra mendaftar.
// Mitra menandai titik di peta (ketuk) atau menekan "Gunakan lokasi saya"
// (GPS, izin lokasi Android). Lokasi ini dipakai untuk pin perkiraan di
// peta mitra terverifikasi, hitung jarak ke konsumen, dan pelacakan live.
// PRIVASI: yang tampil ke konsumen HANYA pin perkiraan (koordinat
// dibulatkan di tampilan publik), BUKAN alamat rumah persis. Alamat lengkap
// baru terlihat setelah konsumen memesan ke mitra itu.
import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../app/constants.dart';
import 'live_location_service.dart';
import 'sewaan_map.dart';

/// Pusat peta awal: Kampung Sewan, Neglasari, Tangerang (konstanta
/// aplikasi). Dulu Yogyakarta — salah untuk pengguna Sewan; titik ini
/// hanya tampilan awal, lokasi yang disimpan adalah pin yang dipilih.
/// (Dibetulkan di ronde pin lokasi checkout, Phase 15.)
const LatLng sewanMapCenter = LatLng(
  SewaanConstants.defaultLat,
  SewaanConstants.defaultLng,
);

class ServiceLocationPicker extends StatefulWidget {
  const ServiceLocationPicker({
    super.key,
    this.initialLat,
    this.initialLng,
    this.onChanged,
    this.onChangedWithAccuracy,
    this.title = 'Lokasi layanan',
    this.subtitle =
        'Tandai titik layanan Anda di peta, atau gunakan lokasi Anda saat ini.',
    this.privacyNote =
        'Privasi: pelanggan hanya melihat pin perkiraan dan jarak, bukan alamat persis Anda. Alamat lengkap baru terlihat setelah ada pesanan.',
  });

  final double? initialLat;
  final double? initialLng;
  final ValueChanged<LatLng>? onChanged;

  /// Seperti [onChanged], ditambah akurasi GPS dalam meter bila titik
  /// berasal dari "Gunakan lokasi saya" (null bila ketukan peta).
  /// Dipakai konfirmasi pin checkout untuk memperingatkan akurasi
  /// buruk (Phase 37).
  final void Function(LatLng point, double? accuracyMeters)?
  onChangedWithAccuracy;

  /// Judul bagian (default teks mitra). Pemakaian pelanggan
  /// (pin lokasi rumah di checkout) mengisi teks sendiri.
  final String title;
  final String subtitle;
  final String privacyNote;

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

  void _pick(LatLng point, {double? accuracyMeters}) {
    setState(() {
      _selected = point;
      _error = null;
    });
    widget.onChanged?.call(point);
    widget.onChangedWithAccuracy?.call(point, accuracyMeters);
  }

  Future<void> _useMyLocation() async {
    setState(() {
      _loadingGps = true;
      _error = null;
    });
    try {
      final position = await _locations.currentPosition();
      if (!mounted) return;
      _pick(
        LatLng(position.latitude, position.longitude),
        accuracyMeters: position.accuracy,
      );
    } on LocationPermissionException catch (e) {
      if (!mounted) return;
      setState(() => _error = e.message);
    } catch (_) {
      if (!mounted) return;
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
        Text(
          widget.title,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(widget.subtitle),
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
                    : 'Pin sudah ditandai \u2713',
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: const TextStyle(color: Colors.red)),
        ],
        const SizedBox(height: 8),
        Text(
          widget.privacyNote,
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
