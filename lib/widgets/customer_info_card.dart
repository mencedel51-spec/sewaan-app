// SEWAAN — Kartu Info Pelanggan untuk Mitra (Phase 32).
//
// Kuncian Riki 9 Des 2026, 08:35 WIB: sebelum menerima pesanan,
// mitra melihat nama pelanggan, jumlah pesanan selesai pelanggan
// itu, dan apakah pelanggan baru — TANPA data pribadi (tanpa nomor
// HP, email, atau alamat lengkap di luar yang sudah ada di pesanan).
//
// Kartu ini dipakai di detail pesanan mitra DAN di layar "pesanan
// masuk" (Phase 31) — selalu SEBELUM tombol Terima/Tolak, karena
// itulah inti kunciannya ("sebelum menerima").
//
// Bila data belum termuat, kartu menampilkan status memuat yang
// jujur; bila gagal (mis. migrasi 0029 belum di-push), menampilkan
// "belum bisa dimuat" — TIDAK PERNAH angka palsu.
//
// Warna eksplisit (pola kartu garansi): latar mint muda + teks
// charcoal, SAMA di mode terang dan gelap, supaya kontras lolos
// di kedua mode (diuji di customer_info_card_test.dart).

import 'package:flutter/material.dart';

import '../app/theme.dart';

/// Label jumlah pesanan selesai: "Pelanggan baru" bila 0,
/// "N pesanan selesai" bila > 0.
String customerCompletedOrdersLabel(int completedCount) =>
    completedCount <= 0 ? 'Pelanggan baru' : '$completedCount pesanan selesai';

/// Kartu info pelanggan untuk mitra.
///
/// - [completedCount] null + [hasError] false = sedang memuat.
/// - [hasError] true = gagal memuat (tampilkan pesan jujur).
/// - [completedCount] angka = sudah dimuat (0 = pelanggan baru).
class CustomerInfoCard extends StatelessWidget {
  const CustomerInfoCard({
    required this.customerName,
    this.completedCount,
    this.hasError = false,
    super.key,
  });

  final String customerName;
  final int? completedCount;
  final bool hasError;

  bool get _isLoading => completedCount == null && !hasError;
  bool get _isNew => completedCount != null && completedCount! <= 0;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: SewaanColors.mintLight,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(SewaanSizes.cardRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: const BoxDecoration(
                color: SewaanColors.emerald,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: const Icon(
                Icons.person,
                color: Colors.white,
                size: 24,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Pelanggan',
                    style: TextStyle(
                      color: SewaanColors.onLightSoft,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    customerName,
                    style: const TextStyle(
                      color: SewaanColors.onLight,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 2),
                  if (_isLoading)
                    const Row(
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Memuat info pelanggan…',
                          style: TextStyle(
                            color: SewaanColors.onLightSoft,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    )
                  else if (hasError)
                    const Text(
                      'Info pelanggan belum bisa dimuat.',
                      style: TextStyle(
                        color: SewaanColors.onLightSoft,
                        fontSize: 13,
                      ),
                    )
                  else
                    Text(
                      _isNew
                          ? 'Belum ada pesanan selesai di SEWAAN.'
                          : '${completedCount!} pesanan selesai di SEWAAN.',
                      style: const TextStyle(
                        color: SewaanColors.onLightSoft,
                        fontSize: 13,
                      ),
                    ),
                ],
              ),
            ),
            if (!_isLoading && !hasError && _isNew) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.amber.shade100,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: const Text(
                  'Pelanggan baru',
                  style: TextStyle(
                    color: SewaanColors.pendingOnLight,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
