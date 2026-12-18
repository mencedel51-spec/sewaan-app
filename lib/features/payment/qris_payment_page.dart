// SEWAAN — Bayar dengan QRIS Shopee.
// Alur v1 (DIKUNCI Riki 10 Des 2026 08:58 WIB):
//   1. Halaman menampilkan kode QR merchant "SEWAAN - HOME SERVICE" +
//      nominal PERSIS yang harus dibayar.
//   2. Pelanggan scan QR (aplikasi apa pun yang mendukung QRIS), isi
//      nominal, bayar.
//   3. Pelanggan ketuk "Saya Sudah Bayar" -> klaim tercatat
//      (transfer_claimed_at, sama seperti klaim transfer manual).
//   4. Status TETAP menunggu sampai ADMIN mengonfirmasi di modul
//      Pembayaran. TIDAK ada konfirmasi otomatis di v1.
//
// Kode QR diambil dari platform_settings (kunci qris_shopee_qr_url) bila
// admin memasang URL; bila kosong, dipakai aset QR bundel (qrisQrAsset)
// — gambar QR ASLI dari poster merchant Riki. Placeholder hanya tampil
// bila keduanya tidak ada — tidak pernah di build peluncuran.
import 'package:flutter/material.dart';

import '../../core/errors.dart';
import '../../core/money.dart';
import '../../data/models/booking.dart';
import '../../data/models/payment.dart';
import '../../data/repositories/payment_repository.dart';
import '../../widgets/loading.dart';
import '../../widgets/primary_button.dart';
import 'qris_payment.dart';

class QrisPaymentPage extends StatefulWidget {
  const QrisPaymentPage({super.key, required this.booking});
  final Booking booking;

  @override
  State<QrisPaymentPage> createState() => _QrisPaymentPageState();
}

class _QrisPaymentPageState extends State<QrisPaymentPage> {
  final _repo = PaymentRepository();
  bool _loading = true;
  bool _claiming = false;
  String? _error;
  String? _doneMessage;
  Payment? _payment;
  String? _qrUrl;
  bool _otherMethodChosen = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final qris = await _repo.qrisPaymentForBooking(widget.booking.id);
      if (qris.isFail) throw Exception(qris.message);
      Payment? payment = qris.value;
      if (payment == null) {
        final any = await _repo.anyPaymentForBooking(widget.booking.id);
        if (any.isFail) throw Exception(any.message);
        if (any.value != null) {
          if (!mounted) return;
          setState(() {
            _otherMethodChosen = true;
            _loading = false;
          });
          return;
        }
        final created = await _repo.createQrisPayment(
          bookingId: widget.booking.id,
          amount: widget.booking.totalPrice,
        );
        if (created.isFail) throw Exception(created.message);
        payment = created.value;
      }
      final qrUrl = await _repo.qrisQrUrl();
      if (!mounted) return;
      setState(() {
        _payment = payment;
        _qrUrl = qrUrl;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = SewaanErrorMessages.from(e);
        _loading = false;
      });
    }
  }

  Future<void> _markPaid() async {
    final payment = _payment;
    if (payment == null) return;
    // Penegasan sebelum klaim tercatat (S-11): klaim bukan lunas,
    // admin tetap memeriksa.
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sudah membayar QRIS?'),
        content: Text(
          'Anda menyatakan sudah membayar ${formatRupiah(widget.booking.totalPrice)} '
          'ke $qrisMerchantName. Admin akan memeriksa pembayaran '
          'Anda; pesanan lanjut setelah admin mengonfirmasi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Belum'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Ya, Saya Sudah Bayar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _claiming = true;
      _error = null;
    });
    try {
      final marked = await _repo.markTransferred(paymentId: payment.id);
      if (marked.isFail) throw Exception(marked.message);
      if (!mounted) return;
      setState(() {
        _doneMessage =
            'Terima kasih! Pembayaran QRIS Anda akan diperiksa admin. '
            'Pesanan lanjut setelah admin mengonfirmasi.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = SewaanErrorMessages.from(e));
    } finally {
      if (mounted) setState(() => _claiming = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Bayar dengan QRIS')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: _loading
            ? const SewaanLoading(message: 'Memuat pembayaran QRIS...')
            : _otherMethodChosen
                ? const SewaanEmptyState(
                    icon: Icons.info,
                    title: 'Metode pembayaran sudah dipilih',
                    subtitle:
                        'Pesanan ini sudah memakai metode pembayaran lain '
                        'yang dipilih saat checkout. Metode tidak bisa '
                        'diganti di versi ini.',
                  )
                : _error != null && _payment == null
                    ? SewaanErrorView(
                        message: _error!,
                        onRetry: _load,
                      )
                    : ListView(
                        children: [
                          Text(
                            'Bayar PERSIS: ${formatRupiah(widget.booking.totalPrice)}',
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text('Merchant: $qrisMerchantName'),
                          Text(
                            'Kode pesanan: ${widget.booking.bookingCode}',
                          ),
                          const SizedBox(height: 16),
                          _buildQrBox(context),
                          const SizedBox(height: 16),
                          const Text(
                            'Cara bayar:',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          const Text(
                            '1. Scan kode QR di atas dengan aplikasi apa pun '
                            'yang mendukung QRIS.\n'
                            '2. Isi nominal PERSIS seperti di atas.\n'
                            '3. Bayar, lalu ketuk "Saya Sudah Bayar" di bawah.',
                          ),
                          const SizedBox(height: 16),
                          if (_payment?.status == 'paid')
                            const Card(
                              child: Padding(
                                padding: EdgeInsets.all(12),
                                child: Text(
                                  'Pembayaran ini sudah dikonfirmasi lunas '
                                  'oleh admin.',
                                ),
                              ),
                            )
                          else if (_payment?.transferClaimedAt != null ||
                              _doneMessage != null)
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Text(
                                  _doneMessage ??
                                      'Pembayaran sudah Anda tandai dibayar. '
                                          'Admin sedang memeriksa. Pesanan '
                                          'lanjut setelah admin mengonfirmasi.',
                                ),
                              ),
                            )
                          else ...[
                            PrimaryButton(
                              label: 'Saya Sudah Bayar',
                              onPressed: _markPaid,
                              isLoading: _claiming,
                              icon: Icons.check_circle,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Pesanan Anda diproses setelah admin '
                              'mengonfirmasi pembayaran. Simpan bukti bayar '
                              'Anda.',
                              style: TextStyle(fontSize: 14),
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 12),
                            Text(
                              _error!,
                              style: const TextStyle(color: Colors.red),
                            ),
                          ],
                        ],
                      ),
      ),
    );
  }

  /// Kotak kode QR. Urutan sumber: (1) URL dari platform_settings bila
  /// admin memasangnya (override); (2) aset QR bundel — gambar QR ASLI
  /// dari poster merchant Riki; (3) placeholder hanya bila keduanya
  /// tidak ada. Jangan pernah menampilkan kode QR palsu.
  Widget _buildQrBox(BuildContext context) {
    final qrUrl = _qrUrl;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            if (qrUrl != null)
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Image.network(
                  qrUrl,
                  width: 240,
                  height: 240,
                  fit: BoxFit.contain,
                  loadingBuilder: (context, child, progress) =>
                      progress == null
                          ? child
                          : const SizedBox(
                              width: 240,
                              height: 240,
                              child: Center(
                                child: CircularProgressIndicator(),
                              ),
                            ),
                  errorBuilder: (context, error, stackTrace) =>
                      _bundledQrImage(),
                ),
              )
            else
              _bundledQrImage(),
            const SizedBox(height: 8),
            Text(
              qrisMerchantName,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  /// Gambar QR ASLI dari aset bundel (fallback bila tidak ada URL).
  /// Bila aset pun gagal dimuat, tampilkan placeholder yang jujur.
  Widget _bundledQrImage() {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Image.asset(
        qrisQrAsset,
        width: 240,
        height: 240,
        fit: BoxFit.contain,
        errorBuilder: (context, error, stackTrace) =>
            const _QrPlaceholder(),
      ),
    );
  }
}

/// Placeholder bila kode QR merchant belum dipasang admin.
class _QrPlaceholder extends StatelessWidget {
  const _QrPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 240,
      height: 240,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.qr_code_2, size: 64),
          SizedBox(height: 12),
          Text(
            'Kode QR QRIS belum dipasang.\n'
            'Admin SEWAAN perlu mengunggah kode QR merchant '
            '"SEWAAN - HOME SERVICE".',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}
