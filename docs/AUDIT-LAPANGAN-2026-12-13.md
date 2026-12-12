# Audit kesiapan lapangan SEWAAN (13 Des 2026)

Fokus Riki: penyempurnaan APK, turun lapangan rekrut mitra,
pelanggan menyusul wilayah sama, pesanan pertama terbukti,
baru online. Video/promosi ditahan.

## Sudah beres (kode + bukti lokal/CI)
- Daftar/login, verifikasi mitra KTP, pasang tarif, online,
  pesan, terima/tolak + hitung mundur, chat in-app, navigasi
  Google Maps + patokan, foto bukti, konfirmasi tunai dua
  pihak, QRIS klaim + admin konfirmasi, pengaduan, garansi
  7 hari, laundry + kurir + MC Acara (data), kontrakan,
  Admin Dashboard, kontras terang/gelap layar utama teruji.
- Test 359/359, analyze 0/0.

## Diperbaiki audit ini (build 12)
- Error mentah: transisi pesanan + laundry kini lewat
  SewaanErrorMessages (23514 pesanan beku jelas, pesan server
  Indonesia diteruskan tanpa kode mentah).

## Catatan jujur
- Halaman payment lama (transfer manual) tidak terhubung rute
  mana pun — mati, tidak tampil ke pengguna.
- Backlog terkunci belum beres tetap antre setelah lapangan:
  struk digital, jam kerja mitra, tulisan besar/Cara Pesan,
  pesanan rutin, mitra favorit, dll. Tidak ditambah fitur baru.

## Menunggu uji live Riki
- run-push-0052.sh (0050 empat slot + 0051 kurir + 0052 MC).
- Pasang APK konsumen build 12 (+ MITRA bila kuota longgar).
- Mitra laundry pertama + kurir daftar/verifikasi/tarif,
  pesanan laundry pertama ujung-ke-ujung.
- Angka server pembaruan disiapkan 12, dinaikkan Riki/admin
  setelah uji live lolos.
