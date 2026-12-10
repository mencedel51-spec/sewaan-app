// SEWAAN - Sakelar berbagi lokasi live untuk mitra, di kartu pesanan aktif.
// Mitra mengontrol berbagi lewat status online + sakelar ini. Berbagi hanya
// berjalan saat pesanan aktif dan aplikasi mitra terbuka (foreground);
// berhenti otomatis saat kartu pesanan ini hilang (pesanan selesai /
// dibatalkan) atau sakelar dimatikan.
import 'dart:async';

import 'package:flutter/material.dart';

import 'live_location_service.dart';

class PartnerLiveSharingTile extends StatefulWidget {
  const PartnerLiveSharingTile({
    super.key,
    required this.partnerId,
    required this.bookingId,
    required this.bookingCode,
    required this.isOnline,
  });

  final String partnerId;
  final String bookingId;
  final String bookingCode;
  final bool isOnline;

  @override
  State<PartnerLiveSharingTile> createState() => _PartnerLiveSharingTileState();
}

class _PartnerLiveSharingTileState extends State<PartnerLiveSharingTile> {
  final LiveLocationService _service = LiveLocationService();
  bool _sharing = false;
  bool _busy = false;
  String? _error;
  DateTime? _lastSentAt;

  @override
  void dispose() {
    if (_sharing) {
      unawaited(_service.stopSharing());
    }
    _service.dispose();
    super.dispose();
  }

  Future<void> _toggle(bool value) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (value) {
        await _service.startSharing(
          partnerId: widget.partnerId,
          bookingId: widget.bookingId,
        );
        if (!mounted) return;
        setState(() {
          _sharing = true;
          _lastSentAt = DateTime.now();
        });
      } else {
        await _service.stopSharing();
        if (!mounted) return;
        setState(() {
          _sharing = false;
          _lastSentAt = null;
        });
      }
    } on LocationPermissionException catch (e) {
      setState(() => _error = e.message);
    } catch (_) {
      setState(
        () => _error = 'Tidak bisa membagikan lokasi. Periksa GPS dan koneksi, lalu coba lagi.',
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: _sharing ? Colors.teal.withOpacity(0.08) : Colors.black12,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Bagikan lokasi live'),
            subtitle: Text(
              !widget.isOnline
                  ? 'Aktifkan status Online dulu agar bisa berbagi lokasi.'
                  : _sharing
                  ? 'Pelanggan pemilik pesanan ini melihat posisi Anda di peta.'
                  : 'Pelanggan hanya melihat lokasi Anda selama pesanan ini berjalan.',
            ),
            value: _sharing,
            onChanged: !widget.isOnline || _busy ? null : _toggle,
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 8),
              child: Text(_error!, style: const TextStyle(color: Colors.red)),
            ),
          if (_sharing && _lastSentAt != null)
            Padding(
              padding: const EdgeInsets.only(left: 8, bottom: 8),
              child: Text(
                'Berbagi lokasi aktif untuk ${widget.bookingCode}.',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
        ],
      ),
    );
  }
}
