-- 0017 Saved addresses: patokan (landmark) on the reused addresses table.
-- Decision: reuse public.addresses from 0001 (it already stores label,
-- address, lat/lng and is_default per owner, with owner-only RLS in 0002).
-- No new table is needed. The only missing piece is the patokan, which
-- bookings gained in 0015, so add the same column here. No new personal
-- data is collected and no billing/limit is changed.
-- Run (only Riki, with the DB password): ./supabase/run-push-0017-saved-address-landmark.sh

alter table public.addresses
  add column if not exists landmark text;

comment on column public.addresses.landmark is
  'Patokan / landmark for this saved address, e.g. near a mosque or shop.';
