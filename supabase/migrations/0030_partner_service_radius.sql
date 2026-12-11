-- 0030_partner_service_radius.sql
-- Phase 34 (11 Des 2026): Radius Layanan Mitra
-- (kuncian Riki 9 Des 2026, 08:35 WIB, poin 11).
--
-- Kuncian: mitra mengatur jarak maksimal orderan yang mau diterima
-- (mis. 3 km dari rumahnya).
--
-- Perubahan:
--   (a) Kolom baru partner_profiles.max_service_radius_km (numeric,
--       null = tanpa batas). Batas wajar via CHECK: bila diisi harus
--       0 < radius <= 100 km. Default null — mitra lama tidak
--       berubah perilakunya sampai mereka mengaturnya sendiri.
--   (b) View publik partner_profiles_public dibuat ulang dengan
--       kolom yang sama, supaya aplikasi pelanggan bisa membaca
--       radius tiap mitra (untuk menyaring daftar penawaran).
--       Definisi lain view TIDAK berubah (security_barrier,
--       hanya mitra terverifikasi, lat/lng tetap dibulatkan 2
--       desimal). Grant select dipertahankan.
--       PENTING (Postgres): CREATE OR REPLACE VIEW HANYA boleh
--       menambah kolom di AKHIR daftar — kolom lama harus tetap
--       di posisi, nama, dan tipe yang sama. Percobaan pertama
--       (11 Des 08:23 WIB) menaruh max_service_radius_km di
--       tengah (setelah total_jobs) dan GAGAL di cloud:
--         ERROR: cannot change name of view column "lat_public"
--                to "max_service_radius_km"
--       karena lat_public bergeser dari posisi 9 ke 10. Karena
--       itu kolom baru ditaruh PALING AKHIR (setelah created_at)
--       — posisi kolom tidak berpengaruh ke aplikasi (Supabase
--       mengembalikan JSON per nama kolom).
--
-- TIDAK perlu perubahan policy/guard:
--   - Update policy partner_profiles (0002) sudah mengizinkan
--     mitra mengubah barisnya sendiri.
--   - Trigger guard_partner_profile_fields (0002) hanya memblokir
--     perubahan verification_status/verified_at/verified_by/
--     rating_avg/rating_count/total_jobs oleh non-admin — kolom
--     radius TIDAK ada di daftar itu, jadi mitra boleh mengubahnya.
--   - RLS view tidak berubah: radius adalah pengaturan layanan
--     publik mitra (seperti bio), bukan data pribadi.
--
-- Penegakan radius (aplikasi, bukan trigger): daftar penawaran di
-- detail layanan menyembunyikan mitra yang jaraknya dari pelanggan
-- melebihi radiusnya (dihitung server-side via RPC
-- nearest_partners, 0011). Bila lokasi pelanggan tidak diketahui
-- atau jarak mitra tidak diketahui, penawaran tetap tampil —
-- jangan menghukum mitra/pelanggan karena data yang tidak ada.

alter table public.partner_profiles
  add column if not exists max_service_radius_km numeric null;

alter table public.partner_profiles
  add constraint partner_profiles_radius_range
  check (
    max_service_radius_km is null
    or (max_service_radius_km > 0 and max_service_radius_km <= 100)
  );

create or replace view public.partner_profiles_public
  with (security_barrier = true) as
select
  id, display_name, bio, verification_status, is_online,
  rating_avg, rating_count, total_jobs,
  round(base_lat, 2) as lat_public,
  round(base_lng, 2) as lng_public,
  created_at,
  max_service_radius_km
from public.partner_profiles
where verification_status = 'verified';

grant select on public.partner_profiles_public
  to anon, authenticated, service_role;
