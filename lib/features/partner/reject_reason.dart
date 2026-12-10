// Alasan penolakan mitra — dipakai BERSAMA oleh halaman Detail
// pesanan dan daftar Pesanan (Phase 25).
//
// Celah yang ditutup: tombol Tolak di DAFTAR Pesanan dulu langsung
// memanggil transisi tanpa dialog, jadi alasan yang tercatat hanya
// placeholder 'Mitra: rejected'. Dialog alasan hanya ada di Detail.
// Sejak ronde ini kedua tombol memakai dialog yang sama, dan catatan
// yang dikirim ke transition_booking untuk penolakan WAJIB alasan
// asli (transitionNote melempar bila alasannya kosong/placeholder).
import 'package:flutter/material.dart';

/// Normalisasi alasan penolakan: null bila kosong atau placeholder.
String? normalizeRejectReason(String? input) {
  final reason = input?.trim();
  if (reason == null || reason.isEmpty) return null;
  if (reason == 'Mitra: rejected') return null;
  return reason;
}

/// Catatan yang dikirim ke transition_booking. Penolakan wajib alasan
/// asli; status lain memakai label default.
String transitionNote({required String toStatus, String? reason}) {
  if (toStatus == 'rejected') {
    final ok = normalizeRejectReason(reason);
    if (ok == null) {
      throw ArgumentError('Penolakan wajib alasan yang diisi mitra.');
    }
    return ok;
  }
  return 'Mitra: $toStatus';
}

/// Dialog alasan penolakan (sama persis seperti di Detail sebelum
/// Phase 25). Alasan wajib: tombol Tolak Pesanan nonaktif selama
/// kolom kosong. Mengembalikan alasan yang sudah dinormalisasi,
/// atau null bila pengguna menekan Batal.
Future<String?> askRejectReason(BuildContext context) async {
  final reasonController = TextEditingController();
  final reason = await showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) {
        return AlertDialog(
          title: const Text('Tolak pesanan'),
          content: TextField(
            controller: reasonController,
            autofocus: true,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Alasan penolakan (wajib)',
              hintText: 'cth: jadwal bentrok',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setDialogState(() {}),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: reasonController.text.trim().isEmpty
                  ? null
                  : () => Navigator.of(context)
                      .pop(reasonController.text.trim()),
              child: const Text('Tolak Pesanan'),
            ),
          ],
        );
      },
    ),
  );
  reasonController.dispose();
  return normalizeRejectReason(reason);
}
