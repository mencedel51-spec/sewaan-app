-- SEWAAN — Migrasi 0041: rekening pencairan mitra + antrean
-- pencairan admin (keputusan Riki 11 Des 2026 20:57 WIB).
--
-- Celah: pelanggan bayar QRIS ke merchant SEWAAN, mitra selesai
-- kerja, admin transfer ke mana? Kini mitra mengisi rekening
-- pencairan (bank/e-wallet) di profilnya; pesanan QRIS selesai
-- masuk antrean pencairan admin + notifikasi lonceng admin supaya
-- bisa ditransfer di detik yang sama setelah konfirmasi. Admin
-- transfer manual lalu menandai sudah ditransfer (sekali saja).
-- Kontrakan jalur QRIS memakai antrean yang sama (nominal
-- owner_amount, sudah dikurangi biaya bertingkat; penandaannya
-- tetap kontrakan_transition 'dana_diteruskan').
-- Pesanan tunai tidak masuk antrean (uang sudah di mitra).
-- Data rekening hanya terlihat admin + mitra pemiliknya.

create table if not exists public.partner_payout_accounts (
  partner_profile_id uuid primary key
    references public.partner_profiles(id) on delete cascade,
  method text not null check (method in ('bank', 'ewallet')),
  provider_name text not null,
  account_number text not null,
  account_name text not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (length(trim(provider_name)) >= 2),
  check (length(trim(account_number)) >= 5),
  check (length(trim(account_name)) >= 3)
);

alter table public.partner_payout_accounts
  enable row level security;

drop policy if exists partner_payout_accounts_owner_all
  on public.partner_payout_accounts;
create policy partner_payout_accounts_owner_all
  on public.partner_payout_accounts
  for all
  using (
    exists (
      select 1 from public.partner_profiles pp
      where pp.id = partner_profile_id and pp.user_id = auth.uid()
    )
  )
  with check (
    exists (
      select 1 from public.partner_profiles pp
      where pp.id = partner_profile_id and pp.user_id = auth.uid()
    )
  );

drop policy if exists partner_payout_accounts_admin_select
  on public.partner_payout_accounts;
create policy partner_payout_accounts_admin_select
  on public.partner_payout_accounts
  for select
  using (
    exists (
      select 1 from public.users u
      where u.id = auth.uid() and u.role = 'admin'
    )
  );

-- Jejak perubahan rekening (anti pengalihan diam-diam).
create table if not exists public.partner_payout_account_changes (
  id uuid primary key default gen_random_uuid(),
  partner_profile_id uuid not null,
  changed_by uuid,
  old_value jsonb,
  new_value jsonb,
  created_at timestamptz not null default now()
);

alter table public.partner_payout_account_changes
  enable row level security;

drop policy if exists partner_payout_changes_admin_select
  on public.partner_payout_account_changes;
create policy partner_payout_changes_admin_select
  on public.partner_payout_account_changes
  for select
  using (
    exists (
      select 1 from public.users u
      where u.id = auth.uid() and u.role = 'admin'
    )
  );

create or replace function public.log_payout_account_change()
  returns trigger
  language plpgsql
  security definer
  set search_path = public
as $$
begin
  insert into public.partner_payout_account_changes
    (partner_profile_id, changed_by, old_value, new_value)
  values (
    new.partner_profile_id,
    auth.uid(),
    case when tg_op = 'UPDATE' then to_jsonb(old) end,
    to_jsonb(new)
  );
  new.updated_at := now();
  return new;
end;
$$;

drop trigger if exists partner_payout_accounts_log
  on public.partner_payout_accounts;
create trigger partner_payout_accounts_log
  before insert or update on public.partner_payout_accounts
  for each row execute function public.log_payout_account_change();

-- Penanda pencairan pesanan jasa.
alter table public.bookings
  add column if not exists payout_at timestamptz;
alter table public.bookings
  add column if not exists payout_note text;

-- Admin menandai sudah ditransfer: hanya QRIS selesai yang
-- pembayarannya terkonfirmasi, dan hanya sekali.
create or replace function public.admin_mark_booking_payout(
  p_booking_id uuid,
  p_note text default null
) returns void
  language plpgsql
  security definer
  set search_path = public
as $$
declare
  v_booking public.bookings;
begin
  if not exists (
    select 1 from public.users
    where id = auth.uid() and role = 'admin'
  ) then
    raise exception 'Hanya admin yang bisa menandai pencairan.';
  end if;

  select * into v_booking
  from public.bookings
  where id = p_booking_id
  for update;

  if not found then
    raise exception 'Pesanan tidak ditemukan.';
  end if;
  if v_booking.status <> 'completed' then
    raise exception 'Pencairan hanya untuk pesanan selesai.';
  end if;
  if v_booking.payment_method <> 'qris' then
    raise exception 'Pesanan tunai tidak dicairkan lewat antrean.';
  end if;
  if not exists (
    select 1 from public.payments p
    where p.booking_id = p_booking_id and p.status = 'paid'
  ) then
    raise exception 'Pembayaran QRIS belum terkonfirmasi.';
  end if;
  if v_booking.payout_at is not null then
    raise exception 'Pesanan ini sudah ditandai cair.';
  end if;

  update public.bookings
  set payout_at = now(),
      payout_note = p_note,
      updated_at = now()
  where id = p_booking_id;

  update public.commissions
  set payout_status = 'paid',
      paid_at = now(),
      updated_at = now()
  where booking_id = p_booking_id;
end;
$$;

grant execute on function
  public.admin_mark_booking_payout(uuid, text)
  to authenticated;

-- Lonceng admin: pesanan QRIS selesai menunggu pencairan.
create or replace function public.notify_admins_booking_payout()
  returns trigger
  language plpgsql
  security definer
  set search_path = public
as $$
begin
  if new.status = 'completed'
    and old.status is distinct from 'completed'
    and new.payment_method = 'qris'
    and new.payout_at is null
    and exists (
      select 1 from public.payments p
      where p.booking_id = new.id and p.status = 'paid'
    ) then
    insert into public.notifications
      (user_id, booking_id, title, body, type)
    select u.id, new.id,
      'Pencairan menunggu: ' || new.booking_code,
      'Pesanan QRIS selesai. Transfer ' ||
        'Rp' || to_char(new.partner_amount, 'FM999G999G999') ||
        ' ke rekening pencairan mitra, lalu tandai sudah '
        'ditransfer di Antrean Pencairan.',
      'payout'
    from public.users u
    where u.role = 'admin';
  end if;
  return new;
end;
$$;

drop trigger if exists bookings_notify_admins_payout
  on public.bookings;
create trigger bookings_notify_admins_payout
  after update of status on public.bookings
  for each row execute function public.notify_admins_booking_payout();

-- Lonceng admin: kontrakan QRIS terbayar ditahan masuk antrean
-- (diteruskan ke pemilik setelah serah terima kunci).
create or replace function public.notify_admins_kontrakan_payout()
  returns trigger
  language plpgsql
  security definer
  set search_path = public
as $$
begin
  if new.status = 'terbayar_ditahan'
    and old.status is distinct from 'terbayar_ditahan' then
    insert into public.notifications
      (user_id, booking_id, title, body, type)
    select u.id, null,
      'Kontrakan terbayar ditahan: ' || new.order_code,
      'Uang QRIS kontrakan ditahan SEWAAN. Teruskan Rp' ||
        to_char(new.owner_amount, 'FM999G999G999') ||
        ' ke rekening pencairan pemilik setelah serah terima '
        'kunci, dari Antrean Pencairan.',
      'payout'
    from public.users u
    where u.role = 'admin';
  end if;
  return new;
end;
$$;

drop trigger if exists kontrakan_notify_admins_payout
  on public.kontrakan_orders;
create trigger kontrakan_notify_admins_payout
  after update of status on public.kontrakan_orders
  for each row execute function public.notify_admins_kontrakan_payout();
