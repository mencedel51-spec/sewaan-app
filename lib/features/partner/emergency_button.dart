// SEWAAN — Tombol Darurat + banner peringatan aktif (Phase 35).
//
// Tombol merah besar di Beranda Mitra — selalu terlihat, satu
// ketukan menuju dialog konfirmasi (bukan langsung kirim, supaya
// ketukan tak sengaja tidak membangunkan admin). Warna eksplisit:
// teks putih di merah gelap (kontras diuji terang + gelap).

import 'package:flutter/material.dart';

/// Tombol DARURAT. [busy] menonaktifkan tombol selama peringatan
/// sedang dikirim.
class EmergencyButton extends StatelessWidget {
  const EmergencyButton({
    required this.onPressed,
    this.busy = false,
    super.key,
  });

  final VoidCallback onPressed;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        onPressed: busy ? null : onPressed,
        icon: busy
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Icon(Icons.warning_amber, color: Colors.white),
        label: Text(
          busy ? 'Mengirim peringatan…' : 'DARURAT — Butuh Bantuan',
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
        style: FilledButton.styleFrom(
          backgroundColor: Colors.red.shade700,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.red.shade700,
          padding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }
}

/// Banner saat mitra punya peringatan darurat AKTIF — admin sudah
/// diberitahu; mitra bisa membatalkannya bila situasi sudah aman.
class ActiveEmergencyBanner extends StatelessWidget {
  const ActiveEmergencyBanner({
    required this.sinceText,
    required this.onCancel,
    this.busy = false,
    super.key,
  });

  /// Keterangan waktu, mis. "11 Des 08:30".
  final String sinceText;
  final VoidCallback onCancel;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.shade300),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Peringatan darurat AKTIF sejak $sinceText',
            style: TextStyle(
              color: Colors.red.shade900,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Admin sudah diberitahu. Bila situasi sudah aman, '
            'batalkan peringatan ini.',
            style: TextStyle(color: Colors.red.shade900),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: busy ? null : onCancel,
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.red.shade900,
              side: BorderSide(color: Colors.red.shade700),
            ),
            child: const Text('Batalkan peringatan'),
          ),
        ],
      ),
    );
  }
}
