-- SEWAAN — Migrasi 0045: foto profil mitra
-- (perintah Riki 12 Des 2026 14:02 WIB).
--
-- Foto memakai users.avatar_url + bucket avatars publik yang
-- sudah ada (orang yang sama). View publik menambah avatar_url
-- di AKHIR supaya pelanggan melihat wajah mitra yang dipilih.
-- Tanpa foto: aplikasi menampilkan inisial nama lingkaran
-- emerald.

create or replace view public.partner_profiles_public
  with (security_barrier = true) as
select
  id, display_name, bio, verification_status, is_online,
  rating_avg, rating_count, total_jobs,
  round(base_lat, 2) as lat_public,
  round(base_lng, 2) as lng_public,
  created_at,
  max_service_radius_km,
  accepted_customer_gender,
  (select u.avatar_url from public.users u
   where u.id = partner_profiles.user_id) as avatar_url
from public.partner_profiles
where verification_status = 'verified';

grant select on public.partner_profiles_public
  to anon, authenticated, service_role;
