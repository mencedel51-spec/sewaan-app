// SEWAAN — Bagian serah terima tunai langsung ke pemilik (0038).
//
// Tampil di kartu pesanan penyewa + pemilik selama jalur tunai ke
// pemilik berjalan: konfirmasi masing-masing pihak + foto serah
// terima kunci/kwitansi. Dua konfirmasi + foto -> menunggu
// verifikasi admin; satu pihak saja menggantung dan admin
// menengahi via chat. Tanpa uang ditahan = tanpa refund SEWAAN.
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/money.dart';
import '../../data/models/kontrakan_order.dart';
import '../../data/repositories/kontrakan_repository.dart';
import 'fee_reminder.dart';
import 'kontrakan_status.dart';

class HandoverCashSection extends StatefulWidget {
  const HandoverCashSection({
    required this.order,
    required this.isRenter,
    required this.onChanged,
    super.key,
  });

  final KontrakanOrder order;
  final bool isRenter;
  final VoidCallback onChanged;

  @override
  State<HandoverCashSection> createState() => _HandoverCashSectionState();
}

class _HandoverCashSectionState extends State<HandoverCashSection> {
  final _repo = KontrakanRepository();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Pengingat tenggat biaya layanan (0039): pemilik, pesanan
    // selesai jalur tunai ke pemilik, belum lunas.
    final o = widget.order;
    if (!widget.isRenter &&
        o.status == 'selesai' &&
        o.paymentMethod == 'tunai_pemilik' &&
        o.feePaidAt == null) {
      final deadline = kontrakanFeeDeadline(
        o.handoverVerifiedAt,
        feeDueAt: o.feeDueAt,
      );
      if (deadline != null) {
        FeeReminder.instance.scheduleForFeeDeadline(
          orderId: o.id,
          orderCode: o.orderCode,
          serviceFee: o.serviceFee,
          deadline: deadline,
        );
      }
    }
    if (!widget.isRenter && o.feePaidAt != null) {
      FeeReminder.instance.cancelForOrder(o.id);
    }
  }

  KontrakanOrder get order => widget.order;

  /// Hanya jalur tunai: metode belum dipilih (null, konfirmasi
  /// pertama yang menetapkannya jadi tunai_pemilik di server)
  /// atau sudah tunai_pemilik. Pesanan QRIS tidak melihat bagian
  /// ini (build 68).
  bool get _visible =>
      (order.paymentMethod == null ||
          order.paymentMethod == 'tunai_pemilik') &&
      (order.status == 'menunggu_pembayaran' ||
          order.status == 'menunggu_verifikasi_serah_terima' ||
          (order.status == 'selesai' &&
              order.paymentMethod == 'tunai_pemilik'));

  Future<void> _confirm() async {
    if (_busy) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          widget.isRenter
              ? 'Sudah bayar tunai ke pemilik?'
              : 'Sudah terima uang dan serahkan kunci?',
        ),
        content: Text(
          widget.isRenter
              ? 'Pastikan uang tunai sudah Anda serahkan ke pemilik '
                    'dan kunci sudah Anda terima. Konfirmasi ini '
                    'tercatat aman di aplikasi dan tidak bisa '
                    'dibatalkan sendiri.'
              : 'Pastikan uang tunai sudah Anda terima dari penyewa '
                    'dan kunci sudah Anda serahkan. Konfirmasi ini '
                    'tercatat aman di aplikasi dan tidak bisa '
                    'dibatalkan sendiri.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Belum'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Ya, sudah'),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    setState(() => _busy = true);
    final result = await _repo.transition(
      orderId: order.id,
      toStatus: widget.isRenter
          ? 'konfirmasi_tunai_pemilik_penyewa'
          : 'konfirmasi_tunai_pemilik_pemilik',
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (result.isFail) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message ?? 'Konfirmasi gagal. Coba lagi.'),
        ),
      );
      return;
    }
    widget.onChanged();
  }

  Future<void> _uploadPhoto() async {
    final picked = await ImagePicker().pickImage(
      source: ImageSource.camera,
      maxWidth: 1280,
      imageQuality: 80,
    );
    if (picked == null || !mounted) return;
    setState(() => _busy = true);
    final uploaded = await _repo.uploadPhoto(picked);
    if (!mounted) return;
    if (uploaded.isFail) {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(uploaded.message ?? 'Foto gagal diunggah.'),
        ),
      );
      return;
    }
    final saved = await _repo.setHandoverPhoto(
      orderId: order.id,
      photoUrl: uploaded.value!,
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (saved.isFail) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(saved.message ?? 'Foto gagal disimpan.'),
        ),
      );
      return;
    }
    widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final myConfirmed = widget.isRenter
        ? order.renterCashConfirmedAt != null
        : order.ownerCashConfirmedAt != null;
    final otherConfirmed = widget.isRenter
        ? order.ownerCashConfirmedAt != null
        : order.renterCashConfirmedAt != null;
    final hasPhoto = order.handoverPhotoUrl != null;
    final feeDeadline = kontrakanFeeDeadline(
      order.handoverVerifiedAt,
      feeDueAt: order.feeDueAt,
    );
    final feeOverdue = kontrakanFeeOverdue(
      status: order.status,
      paymentMethod: order.paymentMethod,
      handoverVerifiedAt: order.handoverVerifiedAt,
      feePaidAt: order.feePaidAt,
      feeDueAt: order.feeDueAt,
      now: DateTime.now(),
    );

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Tunai langsung ke pemilik saat serah terima kunci',
            style: TextStyle(
              color: scheme.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          if (order.status == 'menunggu_pembayaran') ...[
            Text(
              widget.isRenter
                  ? 'Bayar tunai ke pemilik HANYA saat kunci '
                        'diserahkan, setelah survei. Lalu konfirmasi '
                        'di sini dan unggah foto serah terima/kwitansi. '
                        'Pembayaran sebelum survei atau tanpa catatan '
                        'aplikasi bukan transaksi SEWAAN dan tidak '
                        'dilindungi. Jalur ini tanpa uang ditahan, '
                        'jadi tanpa refund SEWAAN.'
                  : 'Terima tunai dari penyewa HANYA saat Anda '
                        'menyerahkan kunci, setelah survei. Lalu '
                        'konfirmasi di sini dan unggah foto serah '
                        'terima/kwitansi.',
            ),
            const SizedBox(height: 4),
            Text(
              'Konfirmasi penyewa: '
              '${order.renterCashConfirmedAt != null ? 'sudah' : 'belum'} • '
              'Konfirmasi pemilik: '
              '${order.ownerCashConfirmedAt != null ? 'sudah' : 'belum'} • '
              'Foto: ${hasPhoto ? 'sudah' : 'belum'}',
            ),
            if (myConfirmed && !otherConfirmed)
              const Text(
                'Menunggu konfirmasi pihak lain. Bila menggantung, '
                'admin akan menengahi lewat chat.',
              ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                if (!myConfirmed)
                  FilledButton(
                    onPressed: _busy ? null : _confirm,
                    child: Text(
                      widget.isRenter
                          ? 'Saya sudah bayar tunai ke pemilik'
                          : 'Saya sudah terima uang dan serahkan kunci',
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _uploadPhoto,
                  icon: const Icon(Icons.photo_camera),
                  label: Text(
                    hasPhoto
                        ? 'Ganti foto serah terima'
                        : 'Unggah foto serah terima',
                  ),
                ),
              ],
            ),
          ],
          if (order.status == 'menunggu_verifikasi_serah_terima')
            const Text(
              'Dua konfirmasi + foto lengkap. Menunggu verifikasi '
              'admin SEWAAN.',
            ),
          if (order.status == 'selesai') ...[
            const Text(
              'Serah terima terverifikasi admin. Selamat menempati / '
              'menyewakan!',
            ),
            if (!widget.isRenter && order.feePaidAt == null)
              Text(
                'Biaya layanan ${formatRupiah(order.serviceFee)} '
                'dibayar ke admin SEWAAN maks 3 hari'
                '${feeDeadline != null ? ' (sebelum ${feeDeadline.day}/${feeDeadline.month} ${feeDeadline.hour.toString().padLeft(2, '0')}.${feeDeadline.minute.toString().padLeft(2, '0')})' : ''}.'
                '${feeOverdue ? ' Lewat tenggat — listing Anda dibekukan sampai lunas.' : ''}',
                style: TextStyle(
                  color: feeOverdue ? scheme.error : scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (!widget.isRenter && order.feePaidAt != null)
              const Text('Biaya layanan sudah lunas. Terima kasih!'),
          ],
          if (hasPhoto) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network(
                order.handoverPhotoUrl!,
                height: 140,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => const Icon(Icons.image, size: 40),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
