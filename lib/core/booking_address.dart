// SEWAAN — Aturan alamat pesanan (Phase 36, temuan uji live 11 Des 2026).
//
// TEMUAN (bukti cloud, bukan dugaan): pesanan SWN-20261211-0012
// (snapshot "p"), 0013 (snapshot ""), dan 0014 (snapshot "") dibuat
// TANPA data lokasi apa pun — address_id null, latitude null,
// longitude null, landmark null/kosong. Mitra tidak tahu harus ke
// mana. Pesanan-pesanan itu dibuat lewat aplikasi konsumen yang
// kemungkinan build lama (validator form sudah ada sejak 10 Des,
// tapi tidak ada pertahanan di bawah form — createBooking maupun
// database menerima snapshot kosong begitu saja).
//
// ATURAN (dikunci ronde ini): sebuah pesanan wajib punya MINIMAL SATU
// sinyal lokasi:
//   1. teks alamat (snapshot) minimal 10 karakter, ATAU
//   2. alamat tersimpan (address_id), ATAU
//   3. pin lokasi (latitude DAN longitude).
// Form checkout tetap mensyaratkan teks alamat >= 10 karakter
// (tidak berubah) — pin tetap opsional, karena alamat tertulis yang
// lengkap sudah cukup bagi mitra untuk menemukan rumah (ditambah
// patokan + foto depan rumah bila ada). Cabang (2) dan (3) hanya
// relevan sebagai pertahanan lapis bawah untuk klien lama / jalur
// lain: mitra tetap punya data lokasi lewat baris alamat tersimpan
// atau pin di peta.
// Logika murni (tanpa Supabase / widget), bisa diuji.
library;

/// Panjang minimal teks alamat (karakter setelah trim).
const int minAddressLength = 10;

/// Apakah pesanan punya minimal satu sinyal lokasi (lihat atas)?
bool hasLocationSignal({
  required String addressSnapshot,
  String? addressId,
  double? latitude,
  double? longitude,
}) {
  if (addressSnapshot.trim().length >= minAddressLength) return true;
  if (addressId != null && addressId.trim().isNotEmpty) return true;
  if (latitude != null && longitude != null) return true;
  return false;
}

/// Validator form checkout (dipakai TextFormField "Alamat pengerjaan").
/// null = valid; string = pesan error yang ditampilkan di bawah field.
String? validateCheckoutAddress(String? value) {
  if (value == null || value.trim().length < minAddressLength) {
    return 'Tulis alamat lengkap (minimal $minAddressLength karakter).';
  }
  return null;
}

/// Pesan gagal untuk pertahanan lapis bawah (createBooking / database).
const String missingAddressMessage =
    'Alamat pengerjaan wajib diisi (minimal 10 karakter), atau pilih '
    'alamat tersimpan, atau tandai pin lokasi di peta.';
