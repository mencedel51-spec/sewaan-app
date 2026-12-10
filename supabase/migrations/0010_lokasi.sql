-- SEWAAN - 0010_lokasi.sql
-- Lokasi live mitra selama pesanan berjalan. Titik layanan mitra sudah ada
-- di partner_profiles.base_lat/base_lng sejak 0001; migrasi ini TIDAK
-- menyentuh migrasi 0001-0009 atau seed.sql.
-- PRIVASI (dikunci): satu baris live per pesanan, hanya selama status
-- accepted / on_the_way / in_progress. RLS: mitra hanya menulis barisnya
-- sendiri untuk pesanan yang ditugaskan kepadanya; konsumen hanya membaca
-- lokasi mitra pada pesanan MILIKNYA yang sedang berjalan; admin membaca
-- semua baris untuk keperluan verifikasi/dukungan. Tidak ada akses publik.

create table if not exists public.partner_live_locations (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references public.partner_profiles (id) on delete cascade,
  booking_id uuid not null references public.bookings (id) on delete cascade,
  lat numeric(10, 7) not null check (lat between -90 and 90),
  lng numeric(10, 7) not null check (lng between -180 and 180),
  accuracy_m numeric check (accuracy_m is null or accuracy_m >= 0),
  heading_deg numeric check (heading_deg is null or (heading_deg >= 0 and heading_deg < 360)),
  speed_mps numeric check (speed_mps is null or speed_mps >= 0),
  recorded_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  constraint partner_live_locations_one_row_per_booking unique (booking_id)
);
comment on table public.partner_live_locations is 'Lokasi live mitra selama pesanan berjalan (accepted/on_the_way/in_progress). Satu baris per pesanan, di-upsert aplikasi mitra dan dihapus saat pesanan selesai/dibatalkan.';
create index if not exists partner_live_locations_partner_idx on public.partner_live_locations (partner_id, recorded_at desc);

alter table public.partner_live_locations enable row level security;
grant select, insert, update, delete on public.partner_live_locations to authenticated;

drop policy if exists "partner_live_locations_partner_write" on public.partner_live_locations;
create policy "partner_live_locations_partner_write"
  on public.partner_live_locations for all to authenticated
  using (
    partner_id in (select id from public.partner_profiles where user_id = auth.uid())
    and exists (
      select 1 from public.bookings b
      where b.id = booking_id and b.partner_id = partner_id
        and b.status in ('accepted', 'on_the_way', 'in_progress')
    )
  )
  with check (
    partner_id in (select id from public.partner_profiles where user_id = auth.uid())
    and exists (
      select 1 from public.bookings b
      where b.id = booking_id and b.partner_id = partner_id
        and b.status in ('accepted', 'on_the_way', 'in_progress')
    )
  );

drop policy if exists "partner_live_locations_customer_read" on public.partner_live_locations;
create policy "partner_live_locations_customer_read"
  on public.partner_live_locations for select to authenticated
  using (
    exists (
      select 1 from public.bookings b
      where b.id = booking_id and b.customer_id = auth.uid()
        and b.status in ('accepted', 'on_the_way', 'in_progress')
    )
  );

drop policy if exists "partner_live_locations_admin_read" on public.partner_live_locations;
create policy "partner_live_locations_admin_read"
  on public.partner_live_locations for select to authenticated
  using (public.is_admin());

-- Realtime: aplikasi konsumen berlangganan perubahan baris live ini.
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and schemaname = 'public'
      and tablename = 'partner_live_locations'
  ) then
    alter publication supabase_realtime add table public.partner_live_locations;
  end if;
end $$;
