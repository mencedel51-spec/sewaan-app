// SEWAAN — Konfirmasi pin lokasi rumah di checkout (logika murni).
//
// Kekhawatiran Riki 11 Des 2026 17:17 WIB: pelanggan bisa memesan
// tanpa mengakuratkan pin; pin asal ketuk / GPS meleset mengantar
// Navigasi mitra ke titik yang salah. Aturan baru:
//   - Pin yang ditandai (ketuk peta / lokasi saat ini) HARUS
//     dikonfirmasi ("Ya, ini rumah saya") sebelum pesanan dibuat;
//     hanya pin terkonfirmasi yang tersimpan.
//   - Akurasi GPS buruk (> 30 m) diberi peringatan untuk
//     menggeser/ketuk pin manual tepat ke rumah.
//   - Alamat tertulis tetap wajib di UI (validator checkout);
//     pin hanya pembantu, alamat + patokan penunjuk utamanya.
// Pin dari alamat tersimpan dianggap sudah terkonfirmasi (pelanggan
// menyimpannya sendiri sebelumnya); mengubahnya butuh konfirmasi lagi.

/// Batas akurasi GPS yang dianggap buruk (meter).
const pinAccuracyWarnThresholdMeters = 30.0;

/// true bila akurasi GPS cukup buruk untuk diperingatkan.
bool pinAccuracyIsPoor(double? accuracyMeters) =>
    accuracyMeters != null && accuracyMeters > pinAccuracyWarnThresholdMeters;

/// Pesan peringatan akurasi, atau null bila akurasi baik/tidak tahu.
String? pinAccuracyWarning(double? accuracyMeters) {
  if (!pinAccuracyIsPoor(accuracyMeters)) return null;
  return 'Akurasi GPS kurang baik (sekitar '
      '${accuracyMeters!.round()} meter). '
      'Geser atau ketuk pin tepat ke rumahmu.';
}

/// true bila pesanan boleh dibuat dari sisi pin: tidak ada pin, atau
/// pin sudah dikonfirmasi pelanggan.
bool pinAllowsSubmit({required bool hasPin, required bool pinConfirmed}) =>
    !hasPin || pinConfirmed;

/// Pesan bila pin belum dikonfirmasi (ditampilkan saat Buat Pesanan).
const pinNotConfirmedMessage =
    'Konfirmasi dulu pin lokasinya: geser pin tepat ke rumahmu, '
    'lalu ketuk "Ya, ini rumah saya".';
