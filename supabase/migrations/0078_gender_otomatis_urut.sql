-- SEWAAN — Migrasi 0078: pencocokan gender Urut/Pijit OTOMATIS
-- (perintah Riki 21 Des 2026: "biar sistem sewaan saja yang
-- mencocokan otomatis mitra dan pelanggan sesuai gender, jadi
-- hilangkan saja fitur itu").
--
-- Sebelumnya mitra memilih menerima pelanggan laki-laki saja /
-- perempuan saja / semua (accepted_customer_gender, 0044).
-- Sekarang pilihan itu tidak dipakai lagi: sistem hanya
-- mempertemukan mitra dan pelanggan berjenis kelamin SAMA untuk
-- layanan gender_match_required (Urut/Pijit). Kolom lama dibiarkan
-- ada (tidak dihapus) supaya migrasi aman dan bisa dibalik, tapi
-- tidak dibaca guard/view/fungsi mana pun lagi.
--
-- Jenis kelamin mitra dibaca dari users.gender milik mitra;
-- mitra mengisinya di Profil Mitra (aplikasi build 75). Bila
-- jenis kelamin pelanggan ATAU mitra belum diisi, pesanan
-- Urut/Pijit ditolak server dengan pesan yang jelas — tidak ada
-- tebakan gender.

-- 1. Guard booking: gender pelanggan harus sama dengan mitra.
create or replace function public.guard_booking_gender_match()
returns trigger
  language plpgsql
  security definer
  set search_path = public
as $$
declare
  v_required boolean;
  v_customer_gender text;
  v_partner_gender text;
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

  select u.gender into v_partner_gender
  from public.partner_profiles pp
  join public.users u on u.id = pp.user_id
  where pp.id = new.partner_id;
  if v_partner_gender is null then
    raise exception 'Mitra ini belum mengisi jenis kelaminnya, jadi belum bisa menerima pesanan Urut/Pijit. Silakan pilih mitra lain.';
  end if;
  if v_partner_gender <> v_customer_gender then
    raise exception 'Demi kenyamanan dan keamanan bersama, Urut/Pijit hanya dilayani mitra berjenis kelamin sama. Silakan pilih mitra lain.';
  end if;
  return new;
end;
$$;

drop trigger if exists bookings_gender_match_guard on public.bookings;
create trigger bookings_gender_match_guard
  before insert on public.bookings
  for each row execute function public.guard_booking_gender_match();

-- 2. View publik: partner_gender ditambah di AKHIR view.
-- View TIDAK boleh di-drop: policy partner_services_select dan
-- bookings_insert bergantung padanya (percobaan pertama 21 Des
-- 2026 gagal di cloud persis karena itu), dan create or replace
-- view tidak boleh mengubah nama/urutan kolom lama. Jadi kolom
-- accepted_customer_gender dipertahankan di posisi yang sama
-- tetapi selalu 'all' (pilihan mitra tidak dipakai lagi), dan
-- partner_gender ('male'/'female'/null milik mitra terverifikasi)
-- ditambah sebagai kolom terakhir — pola yang sama seperti
-- penambahan kolom view di 0044/0045/0063. Aplikasi build 75
-- menyaring daftar mitra Urut/Pijit memakai partner_gender.
create or replace view public.partner_profiles_public
  with (security_barrier = true) as
select
  pp.id, pp.display_name, pp.bio, pp.verification_status, pp.is_online,
  pp.rating_avg, pp.rating_count, pp.total_jobs,
  round(pp.base_lat, 2) as lat_public,
  round(pp.base_lng, 2) as lng_public,
  pp.created_at,
  pp.max_service_radius_km,
  'all'::text as accepted_customer_gender,
  (select u.avatar_url from public.users u
   where u.id = pp.user_id) as avatar_url,
  pp.work_hours,
  pp.gallery_urls,
  (select u.gender from public.users u
   where u.id = pp.user_id) as partner_gender
from public.partner_profiles pp
where pp.verification_status = 'verified';

grant select on public.partner_profiles_public
  to anon, authenticated, service_role;

-- 3. Mitra pengganti (reassign_booking, ditulis ulang dari 0076):
-- syarat gender kini gender mitra pengganti = gender pelanggan.
create or replace function public.reassign_booking(
  p_booking uuid,
  p_reason text default null
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_booking public.bookings%rowtype;
  v_actor uuid := auth.uid();
  v_is_admin boolean;
  v_service_id uuid;
  v_gender_required boolean;
  v_customer_gender text;
  v_next_partner uuid;
  v_next_service uuid;
  v_next_user uuid;
  v_unit_price int;
  v_service_price int;
  v_fee int;
  v_fee_raw text;
  v_rate numeric;
  v_commission int;
  v_total int;
begin
  if v_actor is null then
    raise exception 'Silakan masuk dulu.';
  end if;
  select * into v_booking
  from public.bookings where id = p_booking for update;
  if not found then
    raise exception 'Pesanan tidak ditemukan.';
  end if;
  v_is_admin := public.is_admin();
  if v_booking.customer_id is distinct from v_actor
     and not v_is_admin
     and not (
       v_booking.status = 'rejected'
       and exists (
         select 1 from public.partner_profiles pp
         where pp.id = v_booking.partner_id and pp.user_id = v_actor
       )
     ) then
    raise exception 'Hanya pelanggan pemilik pesanan, admin, atau mitra yang menolak pesanan ini yang bisa mencarikan mitra pengganti.';
  end if;
  if v_booking.status not in ('pending', 'rejected') then
    raise exception 'Mitra pengganti hanya untuk pesanan yang menunggu atau ditolak mitra.';
  end if;

  select ps.service_id, coalesce(s.gender_match_required, false)
    into v_service_id, v_gender_required
  from public.partner_services ps
  join public.services s on s.id = ps.service_id
  where ps.id = v_booking.partner_service_id;
  if v_service_id is null then
    raise exception 'Layanan pesanan tidak ditemukan.';
  end if;
  select gender into v_customer_gender
  from public.users where id = v_booking.customer_id;

  select ps.partner_id, ps.id, pp.user_id, ps.price
    into v_next_partner, v_next_service, v_next_user, v_unit_price
  from public.partner_services ps
  join public.partner_profiles pp on pp.id = ps.partner_id
  join public.users pu on pu.id = pp.user_id
  where ps.service_id = v_service_id
    and ps.partner_id <> v_booking.partner_id
    and pp.user_id <> v_booking.customer_id
    and ps.is_available
    and ps.deleted_at is null
    and ps.archived_at is null
    and pp.verification_status = 'verified'
    and pp.is_online
    and pu.phone is not null and btrim(pu.phone) <> ''
    and exists (
      select 1 from public.partner_payout_accounts pa
      where pa.partner_id = pp.id
    )
    and (
      not v_gender_required
      or (v_customer_gender is not null and pu.gender = v_customer_gender)
    )
  order by
    case
      when v_booking.latitude is not null
       and v_booking.longitude is not null
       and pp.base_lat is not null
       and pp.base_lng is not null
      then 6371 * acos(least(1, greatest(-1,
        sin(radians(v_booking.latitude)) * sin(radians(pp.base_lat)) +
        cos(radians(v_booking.latitude)) * cos(radians(pp.base_lat)) *
        cos(radians(v_booking.longitude - pp.base_lng))
      )))
    end asc nulls last,
    pp.rating_avg desc,
    pp.rating_count desc,
    pp.no_response_count asc
  limit 1;

  if v_next_partner is null then
    return null;
  end if;

  -- Harga layanan pengganti. Biaya layanan mengikuti pesanan asal
  -- (0076): pesanan gratis 3 pertama tetap gratis walau mitra
  -- diganti, pesanan berbayar tetap Rp1.000 — tidak dihitung ulang.
  v_service_price := v_unit_price * greatest(v_booking.quantity, 1);
  v_fee := coalesce(v_booking.service_fee, 0);
  v_rate := public.get_commission_rate();
  v_total := v_service_price + v_fee;
  v_commission := v_fee + round(v_service_price * v_rate / 100)::int;

  if exists (
    select 1 from public.payments
    where booking_id = p_booking and status = 'paid'
  ) then
    raise exception 'Pesanan sudah lunas, mitra tidak bisa diganti.';
  end if;

  -- Flag internal agar guard update bookings/payments mengizinkan
  -- perubahan status/harga lewat RPC ini (pola transition_booking).
  perform set_config('sewaan.internal_update', 'true', true);

  if coalesce(p_reason, '') = 'no_response' then
    update public.partner_profiles
       set no_response_count = no_response_count + 1
     where id = v_booking.partner_id;
  end if;

  update public.bookings
     set partner_id = v_next_partner,
         partner_service_id = v_next_service,
         service_price = v_service_price,
         service_fee = v_fee,
         total_price = v_total,
         commission_amount = v_commission,
         partner_amount = v_total - v_commission,
         status = 'pending',
         cancel_reason = null,
         cancelled_by = null,
         reassigned_count = reassigned_count + 1,
         updated_at = now()
   where id = p_booking;

  -- Nominal pembayaran yang belum lunas mengikuti total baru.
  -- Klaim bayar yang sudah masuk tetap tercatat; admin mencocokkan
  -- selisihnya manual saat konfirmasi (QRIS statis).
  update public.payments
     set amount = v_total, updated_at = now()
   where booking_id = p_booking and status <> 'paid';

  insert into public.notifications
    (user_id, booking_id, title, body, type)
  values
    (v_next_user, p_booking,
     'Pesanan baru: ' || v_booking.booking_code,
     'Anda dipilih sebagai mitra pengganti. Buka aplikasi untuk '
     || 'melihat dan menerima pesanan ini.', 'booking'),
    (v_booking.customer_id, p_booking,
     'Mitra pengganti ditemukan: ' || v_booking.booking_code,
     'Pesanan Anda diteruskan ke mitra pengganti dengan harga '
     || 'layanan mitra tersebut. Lihat detail pesanan Anda.',
     'booking');

  return v_next_partner;
end;
$$;

revoke execute on function public.reassign_booking(uuid, text) from public;
grant execute on function public.reassign_booking(uuid, text) to authenticated, service_role;
