// Alasan penolakan — dipakai BERSAMA oleh halaman Detail pesanan,
// daftar Pesanan (Phase 25), dan dialog Tolak pembayaran admin
// (Phase 28).
//
// Celah yang ditutup: tombol Tolak di DAFTAR Pesanan dulu langsung
// memanggil transisi tanpa dialog, jadi alasan yang tercatat hanya
// placeholder 'Mitra: rejected'. Dialog alasan hanya ada di Detail.
// Sejak ronde ini kedua tombol memakai dialog yang sama, dan catatan
// yang dikirim ke transition_booking untuk penolakan WAJIB alasan
// asli (transitionNote melempar bila alasannya kosong/placeholder).
// Phase 28: dialog Tolak pembayaran admin dulu juga tidak pernah
// meminta alasan — AdminApi.rejectPayment selalu mengirim note
// default 'Pembayaran ditolak oleh admin' — sehingga jejak 0008
// mencatat alasan generik, bukan alasan asli.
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
/// Phase 25). Alasan wajib: tombol konfirmasi nonaktif selama kolom
/// kosong. Mengembalikan alasan yang sudah dinormalisasi, atau null
/// bila pengguna menekan Batal. Judul/label/hint/tombol/deskripsi
/// bisa disesuaikan pemakai (mis. dialog Tolak pembayaran admin)
/// tanpa mengubah perilaku wajib-alasan ini.
///
/// Controller teks dimiliki widget dialog sendiri dan dibuang di
/// dispose()-nya — bukan langsung setelah showDialog kembali —
/// supaya animasi keluar dialog tidak memakai controller yang sudah
/// dibuang (cacat yang ditemukan test widget Phase 28).
Future<String?> askRejectReason(
  BuildContext context, {
  String title = 'Tolak pesanan',
  String? description,
  String fieldLabel = 'Alasan penolakan (wajib)',
  String hint = 'cth: jadwal bentrok',
  String confirmLabel = 'Tolak Pesanan',
}) async {
  final reason = await showDialog<String>(
    context: context,
    builder: (context) => _RejectReasonDialog(
      title: title,
      description: description,
      fieldLabel: fieldLabel,
      hint: hint,
      confirmLabel: confirmLabel,
    ),
  );
  return normalizeRejectReason(reason);
}

class _RejectReasonDialog extends StatefulWidget {
  const _RejectReasonDialog({
    required this.title,
    this.description,
    required this.fieldLabel,
    required this.hint,
    required this.confirmLabel,
  });

  final String title;
  final String? description;
  final String fieldLabel;
  final String hint;
  final String confirmLabel;

  @override
  State<_RejectReasonDialog> createState() => _RejectReasonDialogState();
}

class _RejectReasonDialogState extends State<_RejectReasonDialog> {
  final _reasonController = TextEditingController();

  @override
  void dispose() {
    _reasonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.description != null) ...[
            Text(widget.description!),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _reasonController,
            autofocus: true,
            maxLines: 2,
            decoration: InputDecoration(
              labelText: widget.fieldLabel,
              hintText: widget.hint,
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _reasonController.text.trim().isEmpty
              ? null
              : () => Navigator.of(context)
                  .pop(_reasonController.text.trim()),
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
