-- SEWAAN — Migrasi 0050: empat slot jemput laundry
-- (Riki 12 Des 2026 17:29 WIB): Pagi 07.00-09.00, Siang
-- 10.00-12.00, Sore 13.00-15.00, Petang 16.00-18.00 WIB.
-- Slot hanya dipilih bila ada kurir online (aplikasi memeriksa
-- lewat RPC hitung kurir online; server menolak slot tidak
-- dikenal dan tanggal lampau).

alter table public.laundry_orders
  drop constraint if exists laundry_orders_pickup_slot_check;
alter table public.laundry_orders
  add constraint laundry_orders_pickup_slot_check
  check (pickup_slot in ('pagi', 'siang', 'sore', 'petang'));

create or replace function public.laundry_couriers_online()
returns int
  language sql
  stable
  security definer
  set search_path = public
as $$
  select count(*)::int
  from public.partner_profiles
  where is_online = true
    and verification_status = 'verified';
$$;

grant execute on function public.laundry_couriers_online()
  to authenticated;
