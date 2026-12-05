-- ============================================================================
-- SEWAAN — Migrasi 0005: Rekening pencairan mitra
-- KOREKSI C7 terhadap DDL Phase 1 (dicatat, bukan diam-diam):
--   Phase 1 §6.3 mewajibkan pencairan mitra via Xendit Disbursement,
--   tetapi DDL §4.4 TIDAK menyediakan tempat menyimpan rekening bank
--   mitra. Tanpa tabel ini Edge Function request-payout tidak mungkin
--   diimplementasikan dengan benar. Ditambahkan di sini (bukan di 0001,
--   karena 0001 sudah dibekukan sebagai salinan DDL Phase 1).
-- ============================================================================

create table partner_payout_accounts (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references partner_profiles(id) on delete cascade,
  bank_code text not null, -- kode bank Xendit, mis. BCA, BNI, BRI, MANDIRI
  account_number text not null,
  account_holder_name text not null,
  is_verified boolean not null default false, -- admin memverifikasi nama pemilik
  is_default boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint payout_account_unique unique (partner_id, bank_code, account_number)
);
create index payout_accounts_partner_idx on partner_payout_accounts(partner_id);
create trigger payout_accounts_updated_at before update on partner_payout_accounts
  for each row execute function set_updated_at();

alter table partner_payout_accounts enable row level security;
create policy payout_accounts_select on partner_payout_accounts for select
  using (exists (select 1 from partner_profiles pp
                 where pp.id = partner_payout_accounts.partner_id
                   and (pp.user_id = auth.uid() or is_admin())));
create policy payout_accounts_insert on partner_payout_accounts for insert
  with check (exists (select 1 from partner_profiles pp
                      where pp.id = partner_payout_accounts.partner_id
                        and pp.user_id = auth.uid()));
create policy payout_accounts_update on partner_payout_accounts for update
  using (exists (select 1 from partner_profiles pp
                 where pp.id = partner_payout_accounts.partner_id
                   and (pp.user_id = auth.uid() or is_admin())))
  with check (exists (select 1 from partner_profiles pp
                      where pp.id = partner_payout_accounts.partner_id
                        and (pp.user_id = auth.uid() or is_admin())));
-- Guard: is_verified hanya admin yang boleh mengubah.
create or replace function guard_payout_account_verified() returns trigger
  language plpgsql as $$
  begin
    if new.is_verified is distinct from old.is_verified
       and not is_admin() and not is_internal() then
      raise exception 'SEWAAN: verifikasi rekening hanya oleh admin';
    end if;
    return new;
  end;
  $$;
create trigger payout_accounts_verified_guard before update on partner_payout_accounts
  for each row execute function guard_payout_account_verified();
