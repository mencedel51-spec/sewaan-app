-- ============================================================================
-- SEWAAN — Migrasi 0024: GRANT tabel Kontrakan (Phase 16, perbaikan).
--
-- Cacat uji Riki 11 Des 00:55 WIB (screenshot, terverifikasi):
-- halaman "Kontrakan Saya" mitra gagal dengan
--   PostgrestException: permission denied for table kontrakan_listings,
--   code 42501
-- dan "Tambah Listing" gagal juga — foto Riki SUDAH terunggah ke
-- bucket kontrakan_photos (00:56 WIB) tapi tabel kontrakan_listings
-- tetap KOSONG: unggah foto berhasil, INSERT listing gagal.
--
-- Penyebab: migrasi 0022 membuat tabel kontrakan_listings +
-- kontrakan_orders, mengaktifkan RLS, dan membuat 8 policy — TAPI
-- tidak ada GRANT tabel apa pun ke role authenticated. Yang ada hanya
-- `grant execute on function public.kontrakan_transition(...)`.
-- Tanpa GRANT, semua query aplikasi sebagai authenticated gagal
-- 42501. Ini BUKAN penolakan policy RLS (itu mengembalikan hasil
-- kosong) — ini hak akses tabel yang belum diberikan.
--
-- Perbaikan: beri GRANT ke authenticated. Policy RLS yang sudah ada
-- tetap yang membatasi BARIS (mitra hanya listing sendiri, pelanggan
-- hanya listing aktif, dst.) — GRANT hanya membuka akses tabel,
-- bukan melewati RLS. Pola yang sama dipakai migrasi 0009 untuk
-- tabel chat (grant select, insert, update ... to authenticated).
--
-- GRANT ini memperbaiki KETIGA sisi sekaligus (semuanya membaca/
-- menulis tabel yang sama sebagai authenticated):
--   - mitra: "Kontrakan Saya" + Tambah/Ubah/Nonaktifkan/Hapus listing
--   - pelanggan: daftar + detail kontrakan, buat pesanan kontrakan
--   - admin: daftar listing + pesanan kontrakan
-- Tidak butuh APK baru: aplikasi Phase 16 yang sudah dirilis langsung
-- bekerja begitu migrasi ini masuk cloud.
-- ============================================================================

grant select, insert, update, delete
  on public.kontrakan_listings to authenticated;

grant select, insert, update, delete
  on public.kontrakan_orders to authenticated;
