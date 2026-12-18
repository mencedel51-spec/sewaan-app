-- ============================================================================
-- 0077 — Mitra menyetor biaya layanan tunai (perintah Riki 19 Des 2026
-- 04:34 WIB: "Buatkan").
--
-- Latar: biaya layanan Rp1.000/pesanan dibayar PELANGGAN (0076), gratis
-- 3 pesanan pertama, upah mitra utuh tanpa potongan. Pada pesanan QRIS/
-- saldo, total (termasuk Rp1.000) masuk ke SEWAAN lebih dulu. Pada
-- pesanan TUNAI, pelanggan membayar harga + Rp1.000 langsung ke mitra,
-- jadi mitra memegang Rp1.000 milik SEWAAN dan wajib menyetornya.
--
-- Aturan:
--   * Tagihan setor tercatat OTOMATIS hanya saat pembayaran tunai
--     benar-benar Lunas (payments.method='cash', status='paid'),
--     pesanan selesai, service_fee > 0, bukan pesanan uji. Pesanan
--     gratis 3 pertama (fee 0), QRIS, dan saldo TIDAK ditagih —
--     biayanya sudah masuk SEWAAN, tidak boleh dobel.
--   * Satu tagihan per pesanan (unique booking_id) — konfirmasi tunai
--     berulang / penandaan admin tidak membuat tagihan kedua.
--   * Mitra menyetor lewat QRIS statis SEWAAN yang sama seperti
--     pembayaran pelanggan: ketuk "Saya Sudah Setor" = KLAIM, bukan
--     uang terverifikasi; admin konfirmasi/tolak manual (pola QRIS
--     statis yang terkunci). Atau potong saldo dompet mitra bila saldo
--     cukup: langsung lunas, tercatat di wallet_transactions, tidak
--     bisa dobel potong (baris tagihan + saldo dikunci, status dicek).
--   * Tagihan yang belum setor/menunggu konfirmasi dibatalkan otomatis
--     bila pesanan dibatalkan (mis. putusan sengketa). Yang sudah lunas
--     setor tetap lunas; pengembalian bila perlu urusan manual admin.
--   * RLS: mitra hanya melihat tagihannya sendiri, admin semua.
--     Tulis hanya lewat RPC security definer di bawah.
-- Idempoten: aman dijalankan ulang (backfill + on conflict do nothing).
-- Uji lokal berurutan 0001-0077 dulu sebelum ke cloud.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Tabel tagihan setor.
-- ----------------------------------------------------------------------------
create table if not exists public.service_fee_deposits (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null unique
    references public.bookings(id) on delete restrict,
  partner_id uuid not null
    references public.partner_profiles(id) on delete restrict,
  amount int not null check (amount > 0),
  -- unpaid = belum setor, claimed = mitra mengaku sudah setor QRIS
  -- (menunggu konfirmasi admin), paid = lunas, cancelled = pesanan
  -- dibatalkan sebelum setor.
  status text not null default 'unpaid'
    check (status in ('unpaid', 'claimed', 'paid', 'cancelled')),
  method text check (method in ('qris', 'wallet')),
  claimed_at timestamptz,
  confirmed_at timestamptz,
  confirmed_by uuid references public.users(id) on delete set null,
  admin_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists service_fee_deposits_partner_idx
  on public.service_fee_deposits(partner_id, status, created_at desc);
create index if not exists service_fee_deposits_status_idx
  on public.service_fee_deposits(status, created_at desc);

drop trigger if exists service_fee_deposits_updated_at
  on public.service_fee_deposits;
create trigger service_fee_deposits_updated_at
  before update on public.service_fee_deposits
  for each row execute function public.set_updated_at();

alter table public.service_fee_deposits enable row level security;
drop policy if exists service_fee_deposits_own_read
  on public.service_fee_deposits;
create policy service_fee_deposits_own_read
  on public.service_fee_deposits
  for select using (
    public.is_admin()
    or exists (
      select 1 from public.partner_profiles pp
      where pp.id = service_fee_deposits.partner_id
        and pp.user_id = auth.uid()
    )
  );
-- Tulis hanya lewat RPC di bawah (security definer). Tidak ada policy
-- insert/update/delete, dan hak tulis peran API dicabut eksplisit.
revoke insert, update, delete on public.service_fee_deposits
  from anon, authenticated;
grant select on public.service_fee_deposits to authenticated;

-- Jenis transaksi dompet baru untuk potong saldo setor.
alter table public.wallet_transactions
  drop constraint if exists wallet_transactions_kind_check;
alter table public.wallet_transactions
  add constraint wallet_transactions_kind_check check (kind in (
    'topup_claim', 'topup_confirmed', 'pay_held',
    'release_to_partner', 'refund', 'dp_held', 'service_fee_deposit'
  ));

-- ----------------------------------------------------------------------------
-- 2. Tagihan otomatis saat pembayaran tunai menjadi Lunas.
--    Berlaku untuk konfirmasi tunai dua pihak, penandaan Lunas manual
--    admin, dan baris pembayaran yang dibuat langsung paid oleh
--    admin/sistem. QRIS/saldo tidak pernah masuk sini.
-- ----------------------------------------------------------------------------
create or replace function public.create_service_fee_deposit()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_booking public.bookings%rowtype;
  v_deposit_id uuid;
  v_partner_user uuid;
begin
  if new.method <> 'cash' or new.status <> 'paid' then
    return new;
  end if;
  if tg_op = 'UPDATE' and old.status = 'paid' then
    return new;
  end if;
  select * into v_booking
  from public.bookings where id = new.booking_id;
  if not found
     or v_booking.status not in ('completed', 'disputed')
     or coalesce(v_booking.service_fee, 0) <= 0
     or coalesce(v_booking.is_test, false) then
    return new;
  end if;
  insert into public.service_fee_deposits
    (booking_id, partner_id, amount)
  values (v_booking.id, v_booking.partner_id, v_booking.service_fee)
  on conflict (booking_id) do nothing
  returning id into v_deposit_id;
  if v_deposit_id is not null then
    select user_id into v_partner_user
    from public.partner_profiles where id = v_booking.partner_id;
    if v_partner_user is not null then
      insert into public.notifications
        (user_id, booking_id, title, body, type)
      values (
        v_partner_user, v_booking.id,
        'Setor biaya layanan: ' || v_booking.booking_code,
        'Pelanggan membayar tunai termasuk biaya layanan Rp'
          || replace(to_char(v_booking.service_fee, 'FM999G999'), ',', '.')
          || ' milik SEWAAN. Upah Anda tetap utuh. Setor lewat '
          || 'Dompet Mitra (QRIS atau potong saldo).',
        'payment'
      );
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists payments_service_fee_deposit_insert
  on public.payments;
create trigger payments_service_fee_deposit_insert
  after insert on public.payments
  for each row execute function public.create_service_fee_deposit();
drop trigger if exists payments_service_fee_deposit_update
  on public.payments;
create trigger payments_service_fee_deposit_update
  after update of status on public.payments
  for each row execute function public.create_service_fee_deposit();

-- Pesanan dibatalkan (mis. putusan sengketa) sebelum setor: tagihan
-- ikut batal supaya mitra tidak ditagih untuk uang yang harus kembali
-- ke pelanggan. Yang sudah lunas setor tidak disentuh.
create or replace function public.cancel_service_fee_deposit()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if new.status = 'cancelled' and old.status <> 'cancelled' then
    update public.service_fee_deposits
       set status = 'cancelled', method = null, claimed_at = null
     where booking_id = new.id
       and status in ('unpaid', 'claimed');
  end if;
  return new;
end;
$$;
drop trigger if exists bookings_service_fee_deposit_cancel
  on public.bookings;
create trigger bookings_service_fee_deposit_cancel
  after update of status on public.bookings
  for each row execute function public.cancel_service_fee_deposit();

-- ----------------------------------------------------------------------------
-- 3. Backfill: pesanan tunai yang sudah terlanjur selesai + Lunas dengan
--    service_fee > 0 sebelum migrasi ini. Aman diulang; mitra diberi
--    tahu hanya untuk tagihan yang benar-benar baru dibuat.
-- ----------------------------------------------------------------------------
with inserted as (
  insert into public.service_fee_deposits
    (booking_id, partner_id, amount)
  select b.id, b.partner_id, b.service_fee
  from public.bookings b
  where b.status in ('completed', 'disputed')
    and coalesce(b.service_fee, 0) > 0
    and not coalesce(b.is_test, false)
    and exists (
      select 1 from public.payments p
      where p.booking_id = b.id
        and p.method = 'cash'
        and p.status = 'paid'
    )
  on conflict (booking_id) do nothing
  returning booking_id, partner_id, amount
)
insert into public.notifications
  (user_id, booking_id, title, body, type)
select pp.user_id, i.booking_id,
       'Setor biaya layanan: ' || b.booking_code,
       'Pelanggan membayar tunai termasuk biaya layanan Rp'
         || replace(to_char(i.amount, 'FM999G999'), ',', '.')
         || ' milik SEWAAN. Upah Anda tetap utuh. Setor lewat '
         || 'Dompet Mitra (QRIS atau potong saldo).',
       'payment'
from inserted i
join public.bookings b on b.id = i.booking_id
join public.partner_profiles pp on pp.id = i.partner_id;

-- ----------------------------------------------------------------------------
-- 4. RPC mitra: klaim sudah setor lewat QRIS (menunggu konfirmasi admin).
-- ----------------------------------------------------------------------------
create or replace function public.claim_service_fee_deposit_qris(
  p_deposit_id uuid
) returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_deposit public.service_fee_deposits%rowtype;
  v_booking_code text;
begin
  if auth.uid() is null then
    raise exception 'Silakan masuk dulu.';
  end if;
  select * into v_deposit
  from public.service_fee_deposits where id = p_deposit_id for update;
  if not found or not exists (
    select 1 from public.partner_profiles pp
    where pp.id = v_deposit.partner_id and pp.user_id = auth.uid()
  ) then
    raise exception 'Tagihan setor tidak ditemukan.';
  end if;
  if v_deposit.status = 'claimed' then
    raise exception 'Setoran ini sudah Anda klaim. Tunggu konfirmasi admin.';
  end if;
  if v_deposit.status <> 'unpaid' then
    raise exception 'Tagihan ini sudah tidak perlu disetor.';
  end if;
  update public.service_fee_deposits
     set status = 'claimed', method = 'qris',
         claimed_at = now(), admin_note = null
   where id = v_deposit.id;
  select booking_code into v_booking_code
  from public.bookings where id = v_deposit.booking_id;
  insert into public.notifications
    (user_id, booking_id, title, body, type)
  select u.id, v_deposit.booking_id,
         'Klaim setor biaya layanan: ' || coalesce(v_booking_code, '-'),
         'Mitra mengaku sudah menyetor biaya layanan Rp'
           || replace(to_char(v_deposit.amount, 'FM999G999'), ',', '.')
           || ' lewat QRIS. Periksa mutasi lalu konfirmasi/tolak '
           || 'di Admin Pembayaran.',
         'payment'
  from public.users u where u.role = 'admin';
end;
$$;
revoke execute on function public.claim_service_fee_deposit_qris(uuid)
  from public;
grant execute on function public.claim_service_fee_deposit_qris(uuid)
  to authenticated;

-- ----------------------------------------------------------------------------
-- 5. RPC mitra: setor dengan potong saldo dompet (langsung lunas).
--    Baris tagihan dan saldo dikunci; status wajib 'unpaid' sehingga
--    ketuk dua kali / klaim QRIS yang sedang menunggu tidak bisa
--    memotong saldo kedua kalinya.
-- ----------------------------------------------------------------------------
create or replace function public.pay_service_fee_deposit_wallet(
  p_deposit_id uuid
) returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_deposit public.service_fee_deposits%rowtype;
  v_balance int;
  v_booking_code text;
begin
  if auth.uid() is null then
    raise exception 'Silakan masuk dulu.';
  end if;
  select * into v_deposit
  from public.service_fee_deposits where id = p_deposit_id for update;
  if not found or not exists (
    select 1 from public.partner_profiles pp
    where pp.id = v_deposit.partner_id and pp.user_id = auth.uid()
  ) then
    raise exception 'Tagihan setor tidak ditemukan.';
  end if;
  if v_deposit.status = 'claimed' then
    raise exception 'Anda sudah mengklaim setor lewat QRIS. Tunggu konfirmasi admin dulu.';
  end if;
  if v_deposit.status <> 'unpaid' then
    raise exception 'Tagihan ini sudah tidak perlu disetor.';
  end if;
  select balance into v_balance
  from public.wallet_balances where user_id = auth.uid() for update;
  if v_balance is null or v_balance < v_deposit.amount then
    raise exception 'Saldo dompet Anda tidak cukup. Setor lewat QRIS saja.';
  end if;
  update public.wallet_balances
     set balance = balance - v_deposit.amount, updated_at = now()
   where user_id = auth.uid();
  select booking_code into v_booking_code
  from public.bookings where id = v_deposit.booking_id;
  -- Guard insert wallet_transactions (0074) hanya mengizinkan klaim isi
  -- saldo dari klien; baris ini ditulis sistem lewat RPC ini.
  perform set_config('sewaan.internal_update', 'true', true);
  insert into public.wallet_transactions
    (user_id, kind, amount, booking_id, note, status)
  values (
    auth.uid(), 'service_fee_deposit', v_deposit.amount,
    v_deposit.booking_id,
    'Setor biaya layanan pesanan ' || coalesce(v_booking_code, '-')
      || ' (potong saldo).',
    'confirmed'
  );
  perform set_config('sewaan.internal_update', 'false', true);
  update public.service_fee_deposits
     set status = 'paid', method = 'wallet',
         confirmed_at = now(), confirmed_by = null,
         admin_note = 'Lunas potong saldo dompet mitra.'
   where id = v_deposit.id;
  insert into public.notifications
    (user_id, booking_id, title, body, type)
  select u.id, v_deposit.booking_id,
         'Setor biaya layanan lunas: ' || coalesce(v_booking_code, '-'),
         'Mitra menyetor biaya layanan Rp'
           || replace(to_char(v_deposit.amount, 'FM999G999'), ',', '.')
           || ' dengan potong saldo dompet. Sudah lunas, tidak perlu '
           || 'konfirmasi.',
         'payment'
  from public.users u where u.role = 'admin';
end;
$$;
revoke execute on function public.pay_service_fee_deposit_wallet(uuid)
  from public;
grant execute on function public.pay_service_fee_deposit_wallet(uuid)
  to authenticated;

-- ----------------------------------------------------------------------------
-- 6. RPC admin: konfirmasi / tolak klaim setor QRIS.
-- ----------------------------------------------------------------------------
create or replace function public.admin_confirm_service_fee_deposit(
  p_deposit_id uuid,
  p_note text default null
) returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_deposit public.service_fee_deposits%rowtype;
  v_partner_user uuid;
  v_booking_code text;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'Hanya admin yang bisa mengonfirmasi setoran.';
  end if;
  select * into v_deposit
  from public.service_fee_deposits where id = p_deposit_id for update;
  if not found then
    raise exception 'Tagihan setor tidak ditemukan.';
  end if;
  if v_deposit.status <> 'claimed' then
    raise exception 'Setoran ini tidak sedang menunggu konfirmasi.';
  end if;
  update public.service_fee_deposits
     set status = 'paid', confirmed_at = now(),
         confirmed_by = auth.uid(),
         admin_note = nullif(btrim(coalesce(p_note, '')), '')
   where id = v_deposit.id;
  select pp.user_id, b.booking_code
    into v_partner_user, v_booking_code
  from public.partner_profiles pp
  join public.bookings b on b.id = v_deposit.booking_id
  where pp.id = v_deposit.partner_id;
  if v_partner_user is not null then
    insert into public.notifications
      (user_id, booking_id, title, body, type)
    values (
      v_partner_user, v_deposit.booking_id,
      'Setoran biaya layanan lunas: ' || coalesce(v_booking_code, '-'),
      'Admin sudah mengonfirmasi setoran biaya layanan Rp'
        || replace(to_char(v_deposit.amount, 'FM999G999'), ',', '.') || ' Anda. Terima kasih.',
      'payment'
    );
  end if;
end;
$$;
revoke execute on function
  public.admin_confirm_service_fee_deposit(uuid, text) from public;
grant execute on function
  public.admin_confirm_service_fee_deposit(uuid, text) to authenticated;

create or replace function public.admin_reject_service_fee_deposit(
  p_deposit_id uuid,
  p_note text
) returns void
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_deposit public.service_fee_deposits%rowtype;
  v_partner_user uuid;
  v_booking_code text;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'Hanya admin yang bisa menolak setoran.';
  end if;
  if coalesce(btrim(p_note), '') = '' then
    raise exception 'Alasan penolakan wajib diisi.';
  end if;
  select * into v_deposit
  from public.service_fee_deposits where id = p_deposit_id for update;
  if not found then
    raise exception 'Tagihan setor tidak ditemukan.';
  end if;
  if v_deposit.status <> 'claimed' then
    raise exception 'Setoran ini tidak sedang menunggu konfirmasi.';
  end if;
  -- Kembali ke belum setor: mitra bisa setor ulang (QRIS/saldo).
  update public.service_fee_deposits
     set status = 'unpaid', method = null, claimed_at = null,
         admin_note = btrim(p_note)
   where id = v_deposit.id;
  select pp.user_id, b.booking_code
    into v_partner_user, v_booking_code
  from public.partner_profiles pp
  join public.bookings b on b.id = v_deposit.booking_id
  where pp.id = v_deposit.partner_id;
  if v_partner_user is not null then
    insert into public.notifications
      (user_id, booking_id, title, body, type)
    values (
      v_partner_user, v_deposit.booking_id,
      'Setoran biaya layanan belum diterima: '
        || coalesce(v_booking_code, '-'),
      'Admin belum menemukan setoran biaya layanan Rp'
        || replace(to_char(v_deposit.amount, 'FM999G999'), ',', '.') || ' Anda. Alasan: '
        || btrim(p_note) || '. Silakan setor ulang lewat Dompet Mitra.',
      'payment'
    );
  end if;
end;
$$;
revoke execute on function
  public.admin_reject_service_fee_deposit(uuid, text) from public;
grant execute on function
  public.admin_reject_service_fee_deposit(uuid, text) to authenticated;
