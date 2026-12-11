-- SEWAAN — Migrasi 0032: pesanan wajib punya lokasi (Phase 36).
--
-- TEMUAN UJI LIVE (11 Des 2026, bukti cloud): pesanan
-- SWN-20261211-0012 (snapshot "p"), 0013 (snapshot ""), dan 0014
-- (snapshot "") dibuat TANPA data lokasi apa pun — address_id null,
-- latitude/longitude null, landmark null/kosong. Mitra tidak tahu
-- harus ke mana. Form checkout sudah memvalidasi alamat (>= 10
-- karakter) sejak 10 Des, dan createBooking kini menolak di klien —
-- tapi klien lama / jalur lain masih bisa lolos. CHECK ini adalah
-- pertahanan lapis terakhir di database: pesanan baru wajib punya
-- MINIMAL SATU sinyal lokasi (teks alamat >= 10 karakter, ATAU
-- alamat tersimpan, ATAU pin latitude+longitude).
--
-- NOT VALID: tiga pesanan uji di atas MELANGGAR aturan ini, jadi
-- constraint dibuat NOT VALID supaya migrasi tidak gagal di data
-- yang sudah ada — aturan berlaku untuk pesanan BARU saja.
-- Setelah pesanan 0013/0014 (masih pending, tanpa alamat) dibatalkan
-- dan 0012 (sudah rejected) tidak lagi relevan, jalankan:
--   ALTER TABLE public.bookings VALIDATE CONSTRAINT
--     bookings_location_required;
-- (boleh lewat psql yang sama; tidak perlu migrasi baru untuk itu.)
ALTER TABLE public.bookings
  ADD CONSTRAINT bookings_location_required
  CHECK (
    length(btrim(coalesce(address_snapshot, ''))) >= 10
    OR address_id IS NOT NULL
    OR (latitude IS NOT NULL AND longitude IS NOT NULL)
  ) NOT VALID;
