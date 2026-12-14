-- SEWAAN — Migrasi 0061: dompet saldo Fase 5
-- (perintah Riki 14 Des 2026 18:57 WIB).
-- Isi saldo lewat QRIS statis + konfirmasi admin (tidak ada
-- konfirmasi otomatis). Bayar dari saldo ditahan garansi
-- 7 hari, diteruskan ke mitra setelah konfirmasi pelanggan
-- atau lewat 7 hari tanpa keluhan (admin melepas).

create table if not exists public.wallet_balances (
  user_id uuid primary key references public.users(id) on delete cascade,
  balance int not null default 0 check (balance >= 0),
  held int not null default 0 check (held >= 0),
  updated_at timestamptz not null default now()
);
alter table public.wallet_balances enable row level security;
drop policy if exists wallet_own_read on public.wallet_balances;
create policy wallet_own_read on public.wallet_balances
  for select using (
    user_id = auth.uid()
    or exists (select 1 from public.users
               where id = auth.uid() and role = 'admin')
  );

create table if not exists public.wallet_transactions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.users(id) on delete cascade,
  kind text not null check (kind in (
    'topup_claim', 'topup_confirmed', 'pay_held',
    'release_to_partner', 'refund', 'dp_held'
  )),
  amount int not null check (amount > 0),
  booking_id uuid references public.bookings(id) on delete set null,
  note text,
  status text not null default 'pending'
    check (status in ('pending', 'confirmed', 'rejected')),
  release_after timestamptz,
  created_at timestamptz not null default now()
);
alter table public.wallet_transactions enable row level security;
drop policy if exists wallet_tx_own on public.wallet_transactions;
create policy wallet_tx_own on public.wallet_transactions
  for select using (
    user_id = auth.uid()
    or exists (select 1 from public.users
               where id = auth.uid() and role = 'admin')
  );
drop policy if exists wallet_tx_insert_own on public.wallet_transactions;
create policy wallet_tx_insert_own on public.wallet_transactions
  for insert with check (user_id = auth.uid());
