// SEWAAN — Halaman pembayaran (scaffold; logika penuh Phase 9).
// Metode:
//  - Tunai: bayar langsung ke mitra (nyata).
//  - Transfer Bank (Manual): instruksi + konfirmasi admin (nyata).
//  - QRIS / VA / E-Wallet: SIMULASI SANDBOX Xendit — label wajib tampil.
import 'package:flutter/material.dart';
import 'package:sewaan/widgets/guarantee_banner.dart';

import '../../app/theme.dart';
import '../../app/constants.dart';
import '../../data/models/booking.dart';
import 'manual_transfer_page.dart';
import '../../core/errors.dart';
import '../../data/repositories/payment_repository.dart';

class PaymentPage extends StatelessWidget {
  const PaymentPage({super.key, required this.booking});
  final Booking booking;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pilih Pembayaran')),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Total yang dibayar: Rp${booking.totalPrice}',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text('Kode pesanan: ${booking.bookingCode}'),
            const GuaranteeBanner(),
            const SizedBox(height: 24),
            _methodTile(
              context,
              icon: Icons.money,
              title: 'Tunai',
              subtitle: 'Bayar langsung ke mitra setelah pekerjaan selesai.',
              onTap: () async {
                // Buat baris payments tunai (status unpaid). Konfirmasi ke
                // PAID bukan di sini: tidak ada kebijakan UPDATE pada tabel
                // payments; hanya confirm-cash-payment (service role) yang
                // bisa, dan function itu masih DRAFT menunggu jawaban pemilik.
                final result = await PaymentRepository().createCashPayment(
                  bookingId: booking.id,
                  amount: booking.totalPrice,
                );
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      result.isOk
                          ? 'Pembayaran tunai dicatat (belum dibayar). Bayar tunai ke mitra setelah pekerjaan selesai; mitra mengonfirmasi di aplikasi.'
                          : SewaanErrorMessages.from(result.message ?? ''),
                    ),
                  ),
                );
              },
            ),
            _methodTile(
              context,
              icon: Icons.account_balance,
              title: 'Transfer Bank (Manual)',
              subtitle: 'Transfer ke rekening SEWAAN, lalu konfirmasi admin.',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ManualTransferPage(booking: booking),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFFFF8E1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                '${SewaanConstants.simulationLabel}: QRIS, Virtual Account, '
                'dan E-Wallet di bawah ini hanya simulasi sandbox — '
                'bukan transaksi sungguhan.',
                style: const TextStyle(color: SewaanColors.onLight),
              ),
            ),
            const SizedBox(height: 12),
            _methodTile(
              context,
              icon: Icons.qr_code,
              title: 'QRIS (SIMULASI)',
              subtitle: 'Bayar dengan QR — simulasi sandbox.',
              onTap: () {
                // TODO Phase 9: create-payment (qris).
              },
            ),
            _methodTile(
              context,
              icon: Icons.account_balance_wallet,
              title: 'Virtual Account / E-Wallet (SIMULASI)',
              subtitle: 'Simulasi sandbox — bukan transaksi sungguhan.',
              onTap: () {
                // TODO Phase 9: create-payment (virtual_account/e_wallet).
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _methodTile(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      child: ListTile(
        leading: Icon(icon, size: 32),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
