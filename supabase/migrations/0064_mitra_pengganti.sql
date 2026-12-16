-- SEWAAN — Migrasi 0064: mitra pengganti otomatis
-- (perintah Riki 17 Des 2026 00:02 WIB).
-- Bila mitra tidak merespons 15 menit / membatalkan, pesanan
-- ditawarkan ke mitra terdekat berikutnya: layanan sama,
-- online, terverifikasi. Yang tidak merespons tercatat.
alter table public.partner_profiles
  add column if not exists no_response_count int not null default 0;
alter table public.bookings
  add column if not exists reassigned_count int not null default 0;

create or replace function public.reassign_booking(p_booking uuid)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_booking public.bookings%rowtype;
  v_next uuid;
begin
  select * into v_booking from public.bookings where id = p_booking;
  if not found then return null; end if;
  update public.partner_profiles
     set no_response_count = no_response_count + 1
   where id = v_booking.partner_id;
  select ps.partner_id into v_next
    from public.partner_services ps
    join public.partner_profiles pp on pp.id = ps.partner_id
   where ps.service_id = (
           select service_id from public.partner_services
            where id = v_booking.partner_service_id)
     and ps.partner_id <> v_booking.partner_id
     and ps.is_available
     and pp.is_online
     and pp.verification_status = 'verified'
   order by pp.no_response_count asc
   limit 1;
  if v_next is null then return null; end if;
  update public.bookings
     set partner_id = v_next,
         reassigned_count = reassigned_count + 1,
         status = 'pending'
   where id = p_booking;
  return v_next;
end;
$$;
