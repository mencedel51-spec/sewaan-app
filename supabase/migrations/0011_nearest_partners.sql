-- SEWAAN - 0011_nearest_partners.sql
-- Urutan "terdekat" memakai jarak server-side dari koordinat presisi
-- (lihat komentar di 0008 pada view partner_profiles_public), BUKAN dari
-- lat_public/lng_public yang dibulatkan. Fungsi ini TIDAK menyentuh
-- migrasi 0001-0009 atau seed.sql; dijalankan pemilik bersama 0010
-- (supabase db push mendorong semua migrasi baru sekaligus).
-- PRIVASI: fungsi hanya mengembalikan kolom publik + distance_km.
-- Koordinat presisi (base_lat/base_lng) tidak pernah keluar dari server.

create or replace function public.nearest_partners(
  p_lat numeric,
  p_lng numeric,
  p_limit int default 20
)
returns table (
  id uuid,
  display_name text,
  bio text,
  verification_status text,
  is_online boolean,
  rating_avg numeric,
  rating_count int,
  total_jobs int,
  lat_public numeric,
  lng_public numeric,
  created_at timestamptz,
  distance_km double precision
)
language sql
stable
security definer
set search_path = public
as $$
  select
    p.id, p.display_name, p.bio, p.verification_status, p.is_online,
    p.rating_avg, p.rating_count, p.total_jobs,
    round(p.base_lat, 2) as lat_public,
    round(p.base_lng, 2) as lng_public,
    p.created_at,
    (6371 * acos(least(1, greatest(-1,
      sin(radians(p_lat)) * sin(radians(p.base_lat)) +
      cos(radians(p_lat)) * cos(radians(p.base_lat)) *
      cos(radians(p_lng - p.base_lng))
    )))) as distance_km
  from public.partner_profiles p
  where p.verification_status = 'verified'
    and p.base_lat is not null
    and p.base_lng is not null
  order by distance_km asc
  limit least(greatest(p_limit, 1), 50);
$$;
comment on function public.nearest_partners(numeric, numeric, int) is 'Mitra terverifikasi terdekat dari satu titik, diurutkan dari yang terdekat. Hanya kolom publik + distance_km yang dikembalikan; koordinat presisi tidak keluar dari server.';
grant execute on function public.nearest_partners(numeric, numeric, int) to anon, authenticated;
