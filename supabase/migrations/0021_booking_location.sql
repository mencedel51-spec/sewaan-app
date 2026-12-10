-- ===========================================================================
-- SEWAAN — Migrasi 0021: Pin lokasi di checkout (bookings.latitude/longitude)
-- Sumber: Perintah Riki 9 Des 2026 05:51 WIB, dikonfirmasi 10 Des 2026
-- 17:40 WIB ("map mitra-pelanggan" = pin lokasi di checkout).
--
-- Alur: pelanggan menandai titik rumah di peta saat checkout (pin bisa
-- digeser); pin disimpan BERSAMA pesanan di kolom ini. Bila pelanggan
-- memilih alamat tersimpan yang sudah punya pin, pin itu yang dipakai
-- (bila digeser di checkout, pin pesanan inilah yang menang — baris
-- alamat tersimpan TIDAK diubah). Bila tidak ada pin, kolom null dan
-- checkout tetap jalan (pin opsional).
--
-- Privasi: TIDAK ada kebijakan RLS baru. Kolom ini bagian dari baris
-- bookings, jadi ikut aturan RLS bookings yang sudah ada: hanya
-- pelanggan pemilik, mitra pemilik pesanan, dan admin yang bisa membaca
-- barisnya. Pin TIDAK terlihat pelanggan lain / mitra lain.
--
-- Navigasi mitra memakai koordinat ini bila ada (lebih akurat daripada
-- alamat tertulis); bila null, Navigasi tetap memakai alamat tertulis.
-- ===========================================================================

alter table public.bookings
  add column if not exists latitude double precision;

alter table public.bookings
  add column if not exists longitude double precision;

comment on column public.bookings.latitude is
  'Pin lokasi rumah pelanggan saat checkout (opsional, migrasi 0021). Hanya terlihat pemilik pesanan (pelanggan, mitra pemilik pesanan, admin) lewat RLS bookings yang sudah ada.';

comment on column public.bookings.longitude is
  'Pin lokasi rumah pelanggan saat checkout (opsional, migrasi 0021). Hanya terlihat pemilik pesanan (pelanggan, mitra pemilik pesanan, admin) lewat RLS bookings yang sudah ada.';
