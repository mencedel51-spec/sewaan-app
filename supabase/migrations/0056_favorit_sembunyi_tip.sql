-- SEWAAN — Migrasi 0056: mitra favorit, sembunyikan mitra, tip
-- (antrean terkunci, perintah Riki 14 Des 2026 00:17 WIB).

create table if not exists public.customer_favorite_partners (
  customer_id uuid not null references public.users(id) on delete cascade,
  partner_id uuid not null references public.partner_profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (customer_id, partner_id)
);
alter table public.customer_favorite_partners enable row level security;
drop policy if exists fav_own on public.customer_favorite_partners;
create policy fav_own on public.customer_favorite_partners
  for all using (customer_id = auth.uid())
  with check (customer_id = auth.uid());

create table if not exists public.customer_hidden_partners (
  customer_id uuid not null references public.users(id) on delete cascade,
  partner_id uuid not null references public.partner_profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (customer_id, partner_id)
);
alter table public.customer_hidden_partners enable row level security;
drop policy if exists hidden_own on public.customer_hidden_partners;
create policy hidden_own on public.customer_hidden_partners
  for all using (customer_id = auth.uid())
  with check (customer_id = auth.uid());

alter table public.bookings
  add column if not exists tip_amount int not null default 0
  check (tip_amount >= 0);
