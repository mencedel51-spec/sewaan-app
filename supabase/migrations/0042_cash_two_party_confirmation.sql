-- SEWAAN — Migrasi 0042: konfirmasi tunai dua pihak
-- (perintah Riki 11 Des 2026 22:52 WIB).
--
-- Pesanan tunai selesai: mitra menekan "Uang tunai sudah
-- diterima", pelanggan menekan "Saya sudah bayar tunai" (urutan
-- bebas). Keduanya -> payment paid + Lunas + masuk Penghasilan
-- mitra. Satu pihak -> pihak lain dapat notifikasi lonceng.
-- Berlaku surut untuk pesanan tunai selesai lama yang unpaid.
-- Admin bisa menandai Lunas manual dengan catatan (tercatat
-- siapa + kapan). Ketidakcocokan lewat Pengaduan.
-- Server menolak: QRIS, belum selesai, bukan pemilik pesanan,
-- penandaan lunas kedua.

alter table public.payments
  add column if not exists cash_partner_confirmed_at timestamptz;
alter table public.payments
  add column if not exists cash_customer_confirmed_at timestamptz;
alter table public.payments
  add column if not exists cash_admin_marked_by uuid;
alter table public.payments
  add column if not exists cash_admin_marked_at timestamptz;
alter table public.payments
  add column if not exists cash_admin_note text;

create or replace function public.confirm_cash_payment(
  p_booking_id uuid
) returns void
  language plpgsql
  security definer
  set search_path = public
as $$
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
$$;

grant execute on function public.confirm_cash_payment(uuid)
  to authenticated;

-- Admin menandai Lunas manual (sengketa/keadaan khusus).
create or replace function public.admin_mark_cash_paid(
  p_booking_id uuid,
  p_note text
) returns void
  language plpgsql
  security definer
  set search_path = public
as $$
declare
  v_booking public.bookings;
  v_payment public.payments;
begin
  if not exists (
    select 1 from public.users
    where id = auth.uid() and role = 'admin'
  ) then
    raise exception 'Hanya admin yang bisa menandai Lunas manual.';
  end if;
  if coalesce(trim(p_note), '') = '' then
    raise exception 'Catatan wajib diisi untuk penandaan manual.';
  end if;

  select * into v_booking
  from public.bookings
  where id = p_booking_id
  for update;
  if not found then
    raise exception 'Pesanan tidak ditemukan.';
  end if;
  if v_booking.status <> 'completed'
    or v_booking.payment_method <> 'cash' then
    raise exception 'Hanya pesanan tunai selesai yang bisa ditandai Lunas.';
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
  set status = 'paid',
      paid_at = now(),
      cash_admin_marked_by = auth.uid(),
      cash_admin_marked_at = now(),
      cash_admin_note = trim(p_note),
      updated_at = now()
  where id = v_payment.id;
end;
$$;

grant execute on function public.admin_mark_cash_paid(uuid, text)
  to authenticated;
