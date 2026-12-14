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

/// Pilihan alasan pembatalan/penolakan mitra TERKUNCI (Riki 9 Des
/// 2026). 'Jadwal bentrok' diverifikasi sistem di migrasi 0063:
/// terbukti = tanpa sanksi, tidak terbukti = ditinjau admin.
const partnerCancelReasons = [
  'Jadwal bentrok',
  'Alamat tidak ditemukan',
  'Pelanggan tidak bisa dihubungi',
  'Lainnya',
];

/// Susun catatan alasan: kategori terkunci di depan (dibaca server
/// untuk verifikasi bentrok), lalu keterangan bebas dan usulan
/// jadwal ulang bila mitra mengisinya.
String composeCancelReason({
  required String category,
  String? detail,
  String? rescheduleProposal,
}) {
  final parts = <String>[category.trim()];
  final d = detail?.trim();
  if (d != null && d.isNotEmpty) parts.add(d);
  final r = rescheduleProposal?.trim();
  if (r != null && r.isNotEmpty) parts.add('Usulan jadwal ulang: $r');
  return parts.join(' — ');
}

/// Catatan yang dikirim ke transition_booking. Penolakan dan
/// pembatalan oleh mitra wajib alasan asli; status lain memakai
/// label default.
String transitionNote({required String toStatus, String? reason}) {
  if (toStatus == 'rejected' || toStatus == 'cancelled') {
    final ok = normalizeRejectReason(reason);
    if (ok == null) {
      throw ArgumentError(
        'Penolakan/pembatalan wajib alasan yang diisi mitra.',
      );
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

  /// Bila diisi: pilihan kategori wajib dipilih dulu (alasan
  /// terkunci mitra/pelanggan), keterangan bebas menjadi pelengkap.
  List<String>? categories,

  /// Mitra boleh mengusulkan jadwal ulang (tercatat di alasan yang
  /// diterima pelanggan + riwayat pesanan).
  bool allowRescheduleProposal = false,
}) async {
  final reason = await showDialog<String>(
    context: context,
    builder: (context) => _RejectReasonDialog(
      title: title,
      description: description,
      fieldLabel: fieldLabel,
      hint: hint,
      confirmLabel: confirmLabel,
      categories: categories,
      allowRescheduleProposal: allowRescheduleProposal,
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
    this.categories,
    this.allowRescheduleProposal = false,
  });

  final String title;
  final String? description;
  final String fieldLabel;
  final String hint;
  final String confirmLabel;
  final List<String>? categories;
  final bool allowRescheduleProposal;

  @override
  State<_RejectReasonDialog> createState() => _RejectReasonDialogState();
}

class _RejectReasonDialogState extends State<_RejectReasonDialog> {
  final _reasonController = TextEditingController();
  final _rescheduleController = TextEditingController();
  String? _category;

  @override
  void dispose() {
    _reasonController.dispose();
    _rescheduleController.dispose();
    super.dispose();
  }

  bool get _canConfirm {
    if (widget.categories != null) {
      if (_category == null) return false;
      // 'Lainnya' tetap wajib keterangan bebas.
      if (_category == 'Lainnya' && _reasonController.text.trim().isEmpty) {
        return false;
      }
      return true;
    }
    return _reasonController.text.trim().isNotEmpty;
  }

  String get _composed {
    if (widget.categories != null && _category != null) {
      return composeCancelReason(
        category: _category!,
        detail: _reasonController.text,
        rescheduleProposal: widget.allowRescheduleProposal
            ? _rescheduleController.text
            : null,
      );
    }
    return _reasonController.text.trim();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.description != null) ...[
              Text(widget.description!),
              const SizedBox(height: 12),
            ],
            if (widget.categories != null) ...[
              const Text(
                'Pilih alasan (wajib):',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in widget.categories!)
                    ChoiceChip(
                      label: Text(c),
                      selected: _category == c,
                      onSelected: (_) => setState(() => _category = c),
                    ),
                ],
              ),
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
            if (widget.allowRescheduleProposal) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _rescheduleController,
                maxLines: 1,
                decoration: const InputDecoration(
                  labelText: 'Usulan jadwal ulang (opsional)',
                  hintText: 'cth: besok jam 09.00',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Batal'),
        ),
        FilledButton(
          onPressed: _canConfirm
              ? () => Navigator.of(context).pop(_composed)
              : null,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}
