create or replace function public.attach_booking_completion(
  p_booking_id uuid,
  p_before_photo_path text default null,
  p_after_photo_path text default null,
  p_customer_signature_path text default null,
  p_partner_signature_path text default null,
  p_signature_refusal_reason text default null
) returns public.booking_completions
  language plpgsql security definer as $$
  declare
    b public.bookings;
    r public.booking_completions;
  begin
    select * into b from public.bookings where id = p_booking_id;
    if not found then
      raise exception 'SEWAAN: booking % tidak ditemukan', p_booking_id;
    end if;
    if not exists (select 1 from public.partner_profiles pp
                    where pp.id = b.partner_id
                      and pp.user_id = auth.uid()) then
      raise exception 'SEWAAN: hanya mitra pemilik pesanan yang boleh melampirkan bukti penyelesaian';
    end if;
    if b.status not in ('accepted', 'on_the_way', 'in_progress', 'completed') then
      raise exception 'SEWAAN: bukti penyelesaian hanya untuk pesanan aktif';
    end if;
    insert into public.booking_completions as c (
      booking_id, before_photo_path, after_photo_path,
      customer_signature_path, partner_signature_path,
      signature_refusal_reason, needs_admin_review)
    values (
      p_booking_id, p_before_photo_path, p_after_photo_path,
      p_customer_signature_path, p_partner_signature_path,
      p_signature_refusal_reason,
      p_signature_refusal_reason is not null
        and btrim(p_signature_refusal_reason) <> '')
    on conflict (booking_id) do update set
      before_photo_path = coalesce(excluded.before_photo_path,
                                   c.before_photo_path),
      after_photo_path = coalesce(excluded.after_photo_path,
                                  c.after_photo_path),
      customer_signature_path = coalesce(excluded.customer_signature_path,
                                         c.customer_signature_path),
      partner_signature_path = coalesce(excluded.partner_signature_path,
                                        c.partner_signature_path),
      signature_refusal_reason = coalesce(excluded.signature_refusal_reason,
                                          c.signature_refusal_reason),
      needs_admin_review = c.needs_admin_review
        or (excluded.signature_refusal_reason is not null
            and btrim(excluded.signature_refusal_reason) <> ''),
      updated_at = now()
    returning * into r;
    return r;
  end;
  $$;

alter function public.attach_booking_completion(uuid, text, text, text, text, text) set search_path = '';
revoke execute on function public.attach_booking_completion(uuid, text, text, text, text, text) from public;
grant execute on function public.attach_booking_completion(uuid, text, text, text, text, text) to authenticated;
