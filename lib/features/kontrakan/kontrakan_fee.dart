// SEWAAN — Biaya layanan Sewa Kontrakan (logika murni, bisa diuji).
//
// DIKUNCI Riki 9 Des 2026 02:07 WIB: biaya layanan berjenjang, dipotong
// dari PEMILIK, hanya pada deal pertama lewat SEWAAN, hanya bila deal
// benar-benar terjadi. Bila survei tidak cocok (refund penuh), pemilik
// TIDAK dipotong apa pun. Biaya TIDAK ditambahkan ke harga penyewa:
// penyewa membayar harga sewa yang tertera; pemilik menerima
// harga - biaya.
//
//   sewa s.d. Rp500.000       → Rp20.000  (mis. sewa 500.000 → terima 480.000)
//   Rp500.001–Rp1.000.000     → Rp30.000  (mis. sewa 750.000 → terima 720.000)
//   di atas Rp1.000.000       → Rp50.000

/// Biaya layanan untuk satu harga sewa [rent] (Rp).
int kontrakanServiceFee(int rent) {
  if (rent <= 500000) return 20000;
  if (rent <= 1000000) return 30000;
  return 50000;
}

/// Bagian pemilik setelah dipotong biaya layanan.
int kontrakanOwnerAmount(int rent) => rent - kontrakanServiceFee(rent);
