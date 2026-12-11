-- SEWAAN — Migrasi 0044: pencocokan gender Urut/Pijit
-- (perintah Riki 12 Des 2026 02:01 WIB).
--
-- Mitra Urut/Pijit menerima pelanggan sesuai gender demi
-- kenyamanan dan keamanan bersama. Dirancang umum
-- (services.gender_match_required) supaya layanan sensitif lain
-- bisa memakai aturan sama nanti; aktif sekarang HANYA
-- Urut/Pijit. Data gender hanya untuk pencocokan ini, tidak
-- ditampilkan ke publik.

alter table public.users
  add column if not exists gender text
  check (gender in ('male', 'female'));

alter table public.partner_profiles
  add column if not exists accepted_customer_gender text
  not null default 'all'
  check (accepted_customer_gender in ('all', 'male', 'female'));

alter table public.services
  add column if not exists gender_match_required boolean
  not null default false;

update public.services
set gender_match_required = true
where slug = 'urut-pijit';

-- Server menolak pesanan tidak cocok (bukan hanya disembunyikan
-- di aplikasi).
create or replace function public.guard_booking_gender_match()
returns trigger
  language plpgsql
  security definer
  set search_path = public
as $$
declare
  v_required boolean;
  v_customer_gender text;
  v_accepted text;
begin
  select s.gender_match_required into v_required
  from public.partner_services ps
  join public.services s on s.id = ps.service_id
  where ps.id = new.partner_service_id;
  if not coalesce(v_required, false) then
    return new;
  end if;

  select gender into v_customer_gender
  from public.users
  where id = new.customer_id;
  if v_customer_gender is null then
    raise exception 'Demi kenyamanan dan keamanan bersama, isi dulu jenis kelamin di Profil sebelum memesan Urut/Pijit.';
  end if;

  select accepted_customer_gender into v_accepted
  from public.partner_profiles
  where id = new.partner_id;
  if coalesce(v_accepted, 'all') <> 'all'
    and v_accepted <> v_customer_gender then
    raise exception 'Maaf, mitra ini hanya menerima pelanggan % untuk Urut/Pijit. Silakan pilih mitra lain.',
      case when v_accepted = 'male' then 'laki-laki' else 'perempuan' end;
  end if;
  return new;
end;
$$;

drop trigger if exists bookings_gender_match_guard on public.bookings;
create trigger bookings_gender_match_guard
  before insert on public.bookings
  for each row execute function public.guard_booking_gender_match();

-- Pilihan mitra adalah pengaturan layanan publik (seperti radius
-- 0030) supaya daftar mitra bisa disaring + diberi label.
-- Kolom baru di AKHIR view (aturan Postgres).
create or replace view public.partner_profiles_public
  with (security_barrier = true) as
select
  id, display_name, bio, verification_status, is_online,
  rating_avg, rating_count, total_jobs,
  round(base_lat, 2) as lat_public,
  round(base_lng, 2) as lng_public,
  created_at,
  max_service_radius_km,
  accepted_customer_gender
from public.partner_profiles
where verification_status = 'verified';

grant select on public.partner_profiles_public
  to anon, authenticated, service_role;
