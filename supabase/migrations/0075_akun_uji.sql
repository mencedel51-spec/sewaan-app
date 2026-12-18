-- ============================================================================
-- 0075 — Akun uji coba khusus (perintah Riki 18 Des 2026: "Bolehkan satu
-- akun untuk uji coba"). Akun Riki role-nya customer (bukan admin), jadi
-- pengecualian admin di 0074 tidak menolongnya, dan menjadikannya admin
-- akan mengarahkan aplikasi pelanggan ke /admin. Jalur yang benar:
-- penanda khusus is_test_account pada SATU akun, ditetapkan lewat akses
-- database langsung (run-push-0075.sh menanyakan email akunnya), tidak
-- bisa ditetapkan sendiri oleh pengguna lewat API.
--
-- Aturan:
--   * Hanya akun is_test_account yang boleh memesan layanan sendiri;
--     mitra biasa tetap ditolak dengan pesan sederhana yang sama.
--   * Pesanan ke diri sendiri otomatis ditandai bookings.is_test oleh
--     trigger (klien tidak bisa memalsukan/menghilangkan tanda ini).
--   * Pesanan uji TIDAK masuk statistik: total_jobs mitra,
--     total_bookings pelanggan, rating mitra, dan hitungan pesanan
--     selesai pelanggan semuanya melewati pesanan is_test. Voucher
--     mitra terbaik dihitung dari statistik itu, jadi pesanan uji juga
--     tidak masuk voucher.
--   * Konfirmasi tunai pesanan uji boleh dilakukan akun uji itu sendiri
--     sampai Lunas; pesanan sendiri non-uji tetap ditolak (0074 K-5).
-- Idempoten: aman dijalankan ulang. Uji lokal berurutan 0001-0075 dulu
-- sebelum ke cloud (pola harness pgserver + stub Supabase).
-- ============================================================================

alter table public.users
  add column if not exists is_test_account boolean not null default false;
alter table public.bookings
  add column if not exists is_test boolean not null default false;

-- ----------------------------------------------------------------------------
-- 1. Penanda akun uji hanya boleh ditetapkan admin/sistem/akses DB langsung.
--    (guard_users_insert + guard_users_role_change dari 0008, ditambah
--    is_test_account; perilaku lain tidak berubah.)
-- ----------------------------------------------------------------------------
create or replace function public.guard_users_insert() returns trigger
  language plpgsql as $$
  begin
    if (new.role is distinct from 'customer' or new.is_active is distinct from true
        or new.is_test_account is distinct from false)
       and not public.is_admin() and not public.is_internal() and not public.is_service_role()
       and session_user <> 'postgres' then
      raise exception 'SEWAAN: pendaftaran hanya boleh sebagai customer aktif';
    end if;
    return new;
  end;
  $$;
alter function public.guard_users_insert() set search_path = '';
drop trigger if exists users_insert_guard on public.users;
create trigger users_insert_guard before insert on public.users
  for each row execute function public.guard_users_insert();

create or replace function public.guard_users_role_change() returns trigger
  language plpgsql security definer as $$
  begin
    if (new.role is distinct from old.role
        or new.is_active is distinct from old.is_active
        or new.is_test_account is distinct from old.is_test_account)
       and not public.is_admin() and not public.is_internal() and not public.is_service_role() then
      raise exception 'SEWAAN: hanya admin yang boleh mengubah role/status akun';
    end if;
    return new;
  end;
  $$;
alter function public.guard_users_role_change() set search_path = '';

-- ----------------------------------------------------------------------------
-- 2. Guard INSERT bookings (0074) + akun uji: pesanan ke diri sendiri
--    hanya untuk akun is_test_account, dan selalu ditandai is_test.
-- ----------------------------------------------------------------------------
create or replace function public.guard_booking_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_partner_user uuid;
  v_service_partner uuid;
  v_is_test_account boolean;
begin
  select user_id into v_partner_user
  from public.partner_profiles where id = new.partner_id;
  -- Tanda uji ditentukan server, bukan klien.
  new.is_test := v_partner_user is not null
                 and v_partner_user = new.customer_id;
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  if new.quantity is null or new.quantity < 1 then
    raise exception 'Jumlah pesanan minimal 1.';
  end if;
  if new.is_test then
    select coalesce(is_test_account, false) into v_is_test_account
    from public.users where id = new.customer_id;
    if not coalesce(v_is_test_account, false) then
      raise exception 'Anda tidak bisa memesan layanan Anda sendiri.';
    end if;
  end if;
  select partner_id into v_service_partner
  from public.partner_services where id = new.partner_service_id;
  if v_service_partner is not null
     and v_service_partner is distinct from new.partner_id then
    raise exception 'Layanan tidak milik mitra terpilih.';
  end if;
  if new.address_id is not null and not exists (
    select 1 from public.addresses
    where id = new.address_id and user_id = new.customer_id
  ) then
    raise exception 'Alamat tersimpan bukan milik Anda.';
  end if;
  new.status := 'pending';
  new.payout_at := null;
  new.payout_note := null;
  new.completed_at := null;
  new.cancelled_by := null;
  new.cancel_reason := null;
  new.cancel_conflict_proven := null;
  new.cancel_needs_admin_review := false;
  new.reassigned_count := 0;
  new.tip_amount := 0;
  new.deleted_at := null;
  return new;
end;
$$;
drop trigger if exists bookings_insert_guard on public.bookings;
create trigger bookings_insert_guard
  before insert on public.bookings
  for each row execute function public.guard_booking_insert();

-- ----------------------------------------------------------------------------
-- 3. Statistik melewati pesanan uji: counter total_jobs/total_bookings
--    (0008), rating mitra (0008), hitungan pesanan selesai pelanggan (0029).
-- ----------------------------------------------------------------------------
create or replace function public.bookings_counter_trigger() returns trigger
  language plpgsql as $$
  begin
    if coalesce(new.is_test, false) then
      return new;
    end if;
    if new.status = 'completed'
       and old.status not in ('completed', 'disputed') then
      perform set_config('sewaan.internal_update', 'true', true);
      update public.partner_profiles set total_jobs = total_jobs + 1 where id = new.partner_id;
      update public.customer_profiles set total_bookings = total_bookings + 1
        where user_id = new.customer_id;
    elsif new.status = 'cancelled' and old.status = 'disputed' then
      perform set_config('sewaan.internal_update', 'true', true);
      update public.partner_profiles set total_jobs = greatest(total_jobs - 1, 0)
        where id = new.partner_id;
      update public.customer_profiles set total_bookings = greatest(total_bookings - 1, 0)
        where user_id = new.customer_id;
    end if;
    return new;
  end;
  $$;
alter function public.bookings_counter_trigger() set search_path = '';

create or replace function public.refresh_partner_rating(p_partner_id uuid) returns void
  language plpgsql security definer as $$
  begin
    perform set_config('sewaan.internal_update', 'true', true);
    update public.partner_profiles pp
       set rating_avg = coalesce((
             select round(avg(r.rating)::numeric, 2)
               from public.reviews r
               join public.bookings b on b.id = r.booking_id
              where r.partner_id = p_partner_id and r.deleted_at is null
                and not coalesce(b.is_test, false)), 0),
           rating_count = (
             select count(*)
               from public.reviews r
               join public.bookings b on b.id = r.booking_id
              where r.partner_id = p_partner_id and r.deleted_at is null
                and not coalesce(b.is_test, false))
     where pp.id = p_partner_id;
    perform set_config('sewaan.internal_update', 'false', true);
  end;
  $$;
alter function public.refresh_partner_rating(uuid) set search_path = '';

create or replace function public.customer_completed_orders_count(
  p_customer_id uuid
) returns integer
  language plpgsql security definer
  set search_path = '' as $$
  declare
    v_count integer;
  begin
    if auth.uid() is null then
      raise exception 'SEWAAN: harus masuk dulu';
    end if;
    if not (
      auth.uid() = p_customer_id
      or public.is_admin()
      or exists (
        select 1 from public.bookings b
        where b.customer_id = p_customer_id
          and exists (
            select 1 from public.partner_profiles pp
            where pp.id = b.partner_id and pp.user_id = auth.uid()
          )
      )
    ) then
      raise exception 'SEWAAN: tidak diizinkan melihat info pelanggan ini';
    end if;
    select count(*)::integer into v_count
    from public.bookings
    where customer_id = p_customer_id
      and status = 'completed'
      and not coalesce(is_test, false);
    return v_count;
  end;
$$;
revoke execute on function public.customer_completed_orders_count(uuid) from public;
grant execute on function public.customer_completed_orders_count(uuid)
  to authenticated, service_role;

-- ----------------------------------------------------------------------------
-- 4. Konfirmasi tunai: pesanan uji boleh dikonfirmasi akun uji sendiri
--    sampai Lunas (fungsi 0074, satu syarat ditambah is_test).
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.confirm_cash_payment(p_booking_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_booking public.bookings;
  v_payment public.payments;
  v_partner_user uuid;
  v_is_partner boolean;
  v_is_customer boolean;
begin
  select * into v_booking
  from public.bookings
  where id = p_booking_id
  for update;
  if not found then
    raise exception 'Pesanan tidak ditemukan.';
  end if;
  if v_booking.status <> 'completed' then
    raise exception 'Konfirmasi tunai hanya untuk pesanan selesai.';
  end if;
  if v_booking.payment_method <> 'cash' then
    raise exception 'Konfirmasi tunai hanya untuk pesanan tunai.';
  end if;

  select user_id into v_partner_user
  from public.partner_profiles
  where id = v_booking.partner_id;
  v_is_partner := v_partner_user = auth.uid();
  v_is_customer := v_booking.customer_id = auth.uid();
  -- 0074 (K-5): satu orang tidak bisa mengonfirmasi dua pihak.
  if v_partner_user is not null
     and v_partner_user = v_booking.customer_id and not public.is_admin()
     and not coalesce(v_booking.is_test, false) then
    raise exception 'Pesanan ke diri sendiri tidak bisa dikonfirmasi tunai.';
  end if;
  if auth.uid() is null then
    raise exception 'Silakan masuk dulu.';
  end if;
  if not v_is_partner and not v_is_customer then
    raise exception 'Hanya mitra dan pelanggan pesanan ini yang bisa mengonfirmasi.';
  end if;

  select * into v_payment
  from public.payments
  where booking_id = p_booking_id
  order by created_at
  limit 1
  for update;
  if not found then
    raise exception 'Catatan pembayaran tidak ditemukan.';
  end if;
  if v_payment.status = 'paid' then
    raise exception 'Pesanan ini sudah Lunas.';
  end if;

  perform set_config('sewaan.internal_update', 'true', true);
  update public.payments
  set cash_partner_confirmed_at = case
        when v_is_partner
        then coalesce(cash_partner_confirmed_at, now())
        else cash_partner_confirmed_at end,
      cash_customer_confirmed_at = case
        when v_is_customer
        then coalesce(cash_customer_confirmed_at, now())
        else cash_customer_confirmed_at end,
      updated_at = now()
  where id = v_payment.id
  returning * into v_payment;

  if v_payment.cash_partner_confirmed_at is not null
    and v_payment.cash_customer_confirmed_at is not null then
    update public.payments
    set status = 'paid', paid_at = now(), updated_at = now()
    where id = v_payment.id;
    insert into public.notifications
      (user_id, booking_id, title, body, type)
    values
      (v_partner_user, p_booking_id,
       'Tunai Lunas: ' || v_booking.booking_code,
       'Konfirmasi tunai dua pihak lengkap. Pesanan Lunas dan '
       'masuk Penghasilan Anda.', 'payment'),
      (v_booking.customer_id, p_booking_id,
       'Tunai Lunas: ' || v_booking.booking_code,
       'Konfirmasi tunai dua pihak lengkap. Pesanan Lunas.',
       'payment');
  else
    insert into public.notifications
      (user_id, booking_id, title, body, type)
    values (
      case when v_is_partner then v_booking.customer_id
           else v_partner_user end,
      p_booking_id,
      'Konfirmasi tunai menunggu: ' || v_booking.booking_code,
      case when v_is_partner
        then 'Mitra menyatakan uang tunai sudah diterima. '
             'Ketuk "Saya sudah bayar tunai" di detail pesanan '
             'bila benar.'
        else 'Pelanggan menyatakan sudah membayar tunai. '
             'Ketuk "Uang tunai sudah diterima" di detail '
             'pesanan bila benar.' end,

      'payment'
    );
  end if;
end;
$function$;

revoke execute on function public.confirm_cash_payment(uuid) from public;
grant execute on function public.confirm_cash_payment(uuid) to authenticated, service_role;
