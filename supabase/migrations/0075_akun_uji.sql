-- Akun uji admin boleh konfirmasi tunai pesanan sendiri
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
     and v_partner_user = v_booking.customer_id and not public.is_admin() then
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
