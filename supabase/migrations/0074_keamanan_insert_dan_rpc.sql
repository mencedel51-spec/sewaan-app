-- ============================================================================
-- SEWAAN — Migrasi 0074: keamanan INSERT + RPC (build 68)
-- Sumber: audit backend 18 Des 2026 (K-1..K-6, T-3, T-4, T-7, T-11,
-- T-12, S-1, S-7) + rancangan §7 butir 1-3,5.
--
-- Isi ringkas:
--   1. Guard BEFORE INSERT: kolom sensitif tidak bisa di-preset klien
--      non-admin (verifikasi mitra/dokumen/rekening dipaksa pending/
--      belum terverifikasi, rating & total nol, klaim bayar kosong,
--      nominal kontrakan & harga laundry dihitung ulang server,
--      larangan pesan ke diri sendiri, relasi ulasan/pengaduan).
--   2. Guard harga booking sadar quantity:
--      service_price = harga satuan * quantity;
--      komisi = round((service_price + fee) * rate / 100).
--   3. RPC: kontrakan_transition aktor hanya auth.uid() (p_actor_id
--      diabaikan, signature dipertahankan); reassign_booking ditulis
--      ulang (aktor pemilik/admin, harga layanan pengganti, mitra
--      pengganti terverifikasi+online+lengkap); confirm_cash_payment
--      menolak mitra = pelanggan; laundry_transition klaim kurir
--      wajib mitra terverifikasi + online; laundry_couriers_online
--      menghitung kurir sungguhan; nearest_partners wajib login +
--      jarak dibulatkan 1 desimal; EXECUTE RPC non-publik dicabut
--      dari PUBLIC lalu diberikan ke authenticated (+ service_role).
--   4. Policy: laundry_select tidak lagi publik (pihak terkait +
--      mitra terverifikasi untuk tugas kurir tersedia — alamat penuh
--      tetap terlihat mitra terverifikasi, sisa risiko dicatat di
--      bawah); reviews_select + service_areas_select hanya
--      authenticated; guard update chat (hanya read_at),
--      conversations (hanya last_message_at), ulasan (relasi tidak
--      bisa dipindah), peringatan darurat (resolved_by tidak bisa
--      dipalsukan).
--   5. Storage: batas ukuran + mime gambar semua bucket; policy
--      insert/update partner_docs + avatars memeriksa folder =
--      id pemilik.
--
-- CATATAN LANGKAH BERIKUT (sengaja TIDAK di migrasi ini):
--   * Bucket booking_house_photos masih publik. Klien lama memakai
--     URL publik foto rumah; urutan aman: klien beralih signed URL
--     dulu (build baru terpasang di warga), BARU bucket diprivatkan
--     di migrasi berikutnya. Memprivatkan sekarang memutus foto
--     pesanan yang sedang berjalan.
--   * Sisa risiko laundry: mitra terverifikasi yang melihat daftar
--     tugas kurir tersedia ikut melihat alamat penuh pesanan
--     menunggu_kurir / siap_diantar tanpa kurir. Versi tersamar
--     (kecamatan/slot saja, alamat penuh setelah klaim) butuh RPC
--     daftar tugas + perubahan klien mitra; dicatat untuk ronde
--     berikutnya.
--
-- PERINGATAN: migrasi ini BELUM diterapkan ke cloud. Wajib diuji
-- lokal berurutan 0001 -> 0074 dulu (harness pgserver + stub
-- Supabase), baru dijalankan ke cloud lewat run-push-0074.sh atas
-- persetujuan Riki. Semua pernyataan idempoten (create or replace,
-- drop ... if exists, do-block untuk constraint) sehingga aman
-- dijalankan ulang.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- 1. Guard INSERT partner_profiles (K-1): mitra tidak bisa
--    memverifikasi dirinya sendiri / mengarang rating saat daftar.
--    Admin + service_role + proses internal tidak diubah (admin
--    boleh membuat profil terverifikasi secara sadar).
-- ----------------------------------------------------------------------------
create or replace function public.guard_partner_profile_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  new.verification_status := 'pending';
  new.verification_note := null;
  new.verified_at := null;
  new.verified_by := null;
  new.is_online := false;
  new.rating_avg := 0;
  new.rating_count := 0;
  new.total_jobs := 0;
  new.no_response_count := 0;
  return new;
end;
$$;
drop trigger if exists partner_profiles_insert_guard
  on public.partner_profiles;
create trigger partner_profiles_insert_guard
  before insert on public.partner_profiles
  for each row execute function public.guard_partner_profile_insert();

-- ----------------------------------------------------------------------------
-- 2. Guard INSERT partner_documents (K-1): dokumen selalu pending,
--    belum ditinjau siapa pun.
-- ----------------------------------------------------------------------------
create or replace function public.guard_partner_document_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  new.status := 'pending';
  new.reviewed_by := null;
  new.reviewed_at := null;
  new.review_note := null;
  return new;
end;
$$;
drop trigger if exists partner_documents_insert_guard
  on public.partner_documents;
create trigger partner_documents_insert_guard
  before insert on public.partner_documents
  for each row execute function public.guard_partner_document_insert();

-- ----------------------------------------------------------------------------
-- 3. Guard INSERT partner_payout_accounts (K-1): rekening baru
--    belum terverifikasi.
-- ----------------------------------------------------------------------------
create or replace function public.guard_payout_account_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  new.is_verified := false;
  return new;
end;
$$;
drop trigger if exists partner_payout_accounts_insert_guard
  on public.partner_payout_accounts;
create trigger partner_payout_accounts_insert_guard
  before insert on public.partner_payout_accounts
  for each row execute function public.guard_payout_account_insert();

-- ----------------------------------------------------------------------------
-- 4. Guard INSERT customer_profiles (K-1): total_bookings mulai 0.
-- ----------------------------------------------------------------------------
create or replace function public.guard_customer_profile_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  new.total_bookings := 0;
  return new;
end;
$$;
drop trigger if exists customer_profiles_insert_guard
  on public.customer_profiles;
create trigger customer_profiles_insert_guard
  before insert on public.customer_profiles
  for each row execute function public.guard_customer_profile_insert();

-- ----------------------------------------------------------------------------
-- 5. Guard INSERT complaints (T-4): status awal open, hasil
--    penyelesaian kosong, booking harus pesanan pengadu sendiri
--    (pelanggan atau mitra pesanan itu), pihak terlapor (bila diisi)
--    harus pihak lain pesanan tersebut.
-- ----------------------------------------------------------------------------
create or replace function public.guard_complaint_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_customer uuid;
  v_partner_user uuid;
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  select b.customer_id, pp.user_id into v_customer, v_partner_user
  from public.bookings b
  join public.partner_profiles pp on pp.id = b.partner_id
  where b.id = new.booking_id;
  if v_customer is null then
    raise exception 'Pesanan pengaduan tidak ditemukan.';
  end if;
  if new.filed_by is distinct from v_customer
     and new.filed_by is distinct from v_partner_user then
    raise exception 'Pengaduan hanya untuk pesanan Anda sendiri.';
  end if;
  if new.against_user_id is not null
     and new.against_user_id is distinct from v_customer
     and new.against_user_id is distinct from v_partner_user then
    raise exception 'Pihak terlapor bukan pihak pesanan ini.';
  end if;
  new.status := 'open';
  new.resolution := null;
  new.resolved_by := null;
  new.resolved_at := null;
  return new;
end;
$$;
drop trigger if exists complaints_insert_guard on public.complaints;
create trigger complaints_insert_guard
  before insert on public.complaints
  for each row execute function public.guard_complaint_insert();

-- ----------------------------------------------------------------------------
-- 6. Guard INSERT + UPDATE reviews (T-4): ulasan hanya untuk mitra
--    pesanan itu sendiri, tidak bisa di-preset terhapus, dan relasi
--    ulasan tidak bisa dipindah sesudahnya oleh non-admin.
-- ----------------------------------------------------------------------------
create or replace function public.guard_review_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_partner uuid;
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  select partner_id into v_partner
  from public.bookings where id = new.booking_id;
  if v_partner is null then
    raise exception 'Pesanan ulasan tidak ditemukan.';
  end if;
  if new.partner_id is distinct from v_partner then
    raise exception 'Ulasan hanya untuk mitra pesanan ini.';
  end if;
  new.deleted_at := null;
  return new;
end;
$$;
drop trigger if exists reviews_insert_guard on public.reviews;
create trigger reviews_insert_guard
  before insert on public.reviews
  for each row execute function public.guard_review_insert();

create or replace function public.guard_review_update()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  if new.booking_id is distinct from old.booking_id
     or new.customer_id is distinct from old.customer_id
     or new.partner_id is distinct from old.partner_id
     or new.deleted_at is distinct from old.deleted_at then
    raise exception 'Ulasan tidak bisa dipindah ke pesanan atau mitra lain.';
  end if;
  return new;
end;
$$;
drop trigger if exists reviews_update_guard on public.reviews;
create trigger reviews_update_guard
  before update on public.reviews
  for each row execute function public.guard_review_update();

-- ----------------------------------------------------------------------------
-- 7. Guard INSERT bookings (K-5, R-4): kolom hasil proses
--    dikosongkan, quantity >= 1, tidak bisa memesan layanan diri
--    sendiri, layanan harus milik mitra terpilih, address_id
--    (bila diisi) harus alamat pelanggan sendiri.
-- ----------------------------------------------------------------------------
create or replace function public.guard_booking_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_partner_user uuid;
  v_service_partner uuid;
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  if new.quantity is null or new.quantity < 1 then
    raise exception 'Jumlah pesanan minimal 1.';
  end if;
  select user_id into v_partner_user
  from public.partner_profiles where id = new.partner_id;
  if v_partner_user is not null
     and v_partner_user = new.customer_id then
    raise exception 'Anda tidak bisa memesan layanan Anda sendiri.';
  end if;
  select partner_id into v_service_partner
  from public.partner_services where id = new.partner_service_id;
  if v_service_partner is not null
     and v_service_partner is distinct from new.partner_id then
    raise exception 'Layanan tidak milik mitra terpilih.';
  end if;
  if new.address_id is not null and not exists (
    select 1 from public.addresses
    where id = new.address_id and user_id = new.customer_id
  ) then
    raise exception 'Alamat tersimpan bukan milik Anda.';
  end if;
  new.status := 'pending';
  new.payout_at := null;
  new.payout_note := null;
  new.completed_at := null;
  new.cancelled_by := null;
  new.cancel_reason := null;
  new.cancel_conflict_proven := null;
  new.cancel_needs_admin_review := false;
  new.reassigned_count := 0;
  new.tip_amount := 0;
  new.deleted_at := null;
  return new;
end;
$$;
drop trigger if exists bookings_insert_guard on public.bookings;
create trigger bookings_insert_guard
  before insert on public.bookings
  for each row execute function public.guard_booking_insert();

-- quantity >= 1 sebagai constraint juga (NOT VALID: data lama
-- tidak menggagalkan migrasi, baris baru tetap dijaga).
do $$
begin
  if not exists (
    select 1 from pg_constraint
    where conname = 'bookings_quantity_min_1'
      and conrelid = 'public.bookings'::regclass
  ) then
    alter table public.bookings
      add constraint bookings_quantity_min_1
      check (quantity >= 1) not valid;
  end if;
end $$;

-- ----------------------------------------------------------------------------
-- 8. Guard harga booking sadar quantity (T-5a). Ditulis ulang dari
--    versi final 0008; satu-satunya penyesuaian: service_price =
--    harga satuan * quantity, total = service_price + fee, komisi
--    = round((service_price + fee) * rate / 100).
-- ----------------------------------------------------------------------------
create or replace function public.guard_bookings_price_insert()
returns trigger
language plpgsql
set search_path to ''
as $$
declare
  v_unit_price int;
  v_service_price int;
  v_fee int;
  v_rate numeric;
  v_commission int;
  v_fee_raw text;
begin
  select price into v_unit_price
  from public.partner_services where id = new.partner_service_id;
  if v_unit_price is null then
    raise exception 'SEWAAN: layanan tidak ditemukan';
  end if;
  if new.quantity is null or new.quantity < 1 then
    raise exception 'Jumlah pesanan minimal 1.';
  end if;
  v_service_price := v_unit_price * new.quantity;
  -- service_fee_default: parse KETAT, fail-closed (sama seperti 0008).
  select value into v_fee_raw from public.platform_settings
  where key = 'service_fee_default';
  if v_fee_raw is null then
    v_fee := 0;
  elsif v_fee_raw !~ '^[0-9]+$' then
    raise exception 'SEWAAN: service_fee_default tidak valid (%) — harus integer >= 0', v_fee_raw;
  else
    v_fee := v_fee_raw::int;
  end if;
  v_rate := public.get_commission_rate();
  v_commission := round((v_service_price + v_fee) * v_rate / 100)::int;
  if new.service_price is distinct from v_service_price
     or new.service_fee is distinct from v_fee
     or new.total_price is distinct from (v_service_price + v_fee)
     or new.commission_amount is distinct from v_commission
     or new.partner_amount is distinct from
          (v_service_price + v_fee - v_commission) then
    raise exception 'SEWAAN: harga booking tidak sesuai harga layanan (service_price=% service_fee=% total_price=% commission_amount=% partner_amount=%)',
      v_service_price, v_fee, v_service_price + v_fee, v_commission,
      v_service_price + v_fee - v_commission;
  end if;
  return new;
end;
$$;

-- ----------------------------------------------------------------------------
-- 9. Guard INSERT payments (K-5): klaim bayar / bukti / lunas /
--    konfirmasi tunai tidak bisa di-preset saat baris dibuat.
-- ----------------------------------------------------------------------------
create or replace function public.guard_payment_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  new.status := 'unpaid';
  new.transfer_claimed_at := null;
  new.proof_storage_path := null;
  new.paid_at := null;
  new.confirmed_by := null;
  new.cash_partner_confirmed_at := null;
  new.cash_customer_confirmed_at := null;
  new.cash_admin_marked_by := null;
  new.cash_admin_marked_at := null;
  new.cash_admin_note := null;
  new.gateway_ref := null;
  return new;
end;
$$;
drop trigger if exists payments_insert_guard on public.payments;
create trigger payments_insert_guard
  before insert on public.payments
  for each row execute function public.guard_payment_insert();

-- ----------------------------------------------------------------------------
-- 10. Guard INSERT wallet_transactions (T-11): klien hanya boleh
--     membuat klaim isi saldo yang menunggu konfirmasi admin.
--     Jenis lain (topup_confirmed/refund/dll) hanya admin/sistem.
-- ----------------------------------------------------------------------------
create or replace function public.guard_wallet_tx_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  if new.kind is distinct from 'topup_claim' then
    raise exception 'Hanya klaim isi saldo yang bisa dibuat dari aplikasi.';
  end if;
  new.status := 'pending';
  new.booking_id := null;
  new.release_after := null;
  return new;
end;
$$;
drop trigger if exists wallet_transactions_insert_guard
  on public.wallet_transactions;
create trigger wallet_transactions_insert_guard
  before insert on public.wallet_transactions
  for each row execute function public.guard_wallet_tx_insert();

-- ----------------------------------------------------------------------------
-- 11. Guard INSERT laundry_orders (T-7): harga per kg dari layanan
--     laundry mitra terpilih (bukan dari klien), mitra terverifikasi,
--     bukan diri sendiri, tanggal jemput tidak lampau (Asia/Jakarta),
--     kolom hasil proses dikosongkan. Trigger lama
--     laundry_before_insert tetap mengisi courier_fee/status/kode.
-- ----------------------------------------------------------------------------
create or replace function public.guard_laundry_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_partner_user uuid;
  v_verified boolean;
  v_price int;
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  select user_id, verification_status = 'verified'
    into v_partner_user, v_verified
  from public.partner_profiles where id = new.laundry_partner_id;
  if v_partner_user is null then
    raise exception 'Mitra laundry tidak ditemukan.';
  end if;
  if not v_verified then
    raise exception 'Mitra laundry belum terverifikasi.';
  end if;
  if v_partner_user = new.customer_id then
    raise exception 'Anda tidak bisa memesan laundry Anda sendiri.';
  end if;
  select ps.price into v_price
  from public.partner_services ps
  join public.services s on s.id = ps.service_id
  where ps.partner_id = new.laundry_partner_id
    and s.slug = 'laundry'
    and ps.is_available
    and ps.deleted_at is null
    and ps.archived_at is null
  order by ps.price asc
  limit 1;
  if v_price is null then
    raise exception 'Mitra ini belum membuka layanan laundry.';
  end if;
  new.price_per_kg := v_price;
  if new.pickup_date is null
     or new.pickup_date < (now() at time zone 'Asia/Jakarta')::date then
    raise exception 'Tanggal jemput laundry tidak boleh lampau.';
  end if;
  new.courier_partner_id := null;
  new.actual_weight_kg := null;
  new.laundry_amount := null;
  new.pickup_photo_url := null;
  new.scale_photo_url := null;
  new.clothes_photo_url := null;
  new.clean_photo_url := null;
  new.handover_photo_url := null;
  new.courier_pickup_done_at := null;
  new.courier_pickup_paid_at := null;
  new.courier_return_done_at := null;
  new.courier_return_paid_at := null;
  new.courier_forfeit_note := null;
  new.customer_confirmed_at := null;
  new.laundry_paid_at := null;
  return new;
end;
$$;
drop trigger if exists laundry_orders_insert_guard
  on public.laundry_orders;
create trigger laundry_orders_insert_guard
  before insert on public.laundry_orders
  for each row execute function public.guard_laundry_insert();

-- ----------------------------------------------------------------------------
-- 12. Guard INSERT kontrakan_orders (K-3): nominal dihitung ulang
--     server dari harga listing + biaya layanan berjenjang yang
--     sama dengan klien (kontrakan_fee.dart, dikunci Riki
--     9 Des 2026): sewa <= 500rb -> 20rb; <= 1jt -> 30rb;
--     di atasnya -> 50rb. Penyewa membayar harga sewa; pemilik
--     menerima harga - biaya. Pemilik tidak bisa menyewa
--     listingnya sendiri.
-- ----------------------------------------------------------------------------
create or replace function public.guard_kontrakan_order_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_price int;
  v_owner_user uuid;
  v_fee int;
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  select l.price, pp.user_id into v_price, v_owner_user
  from public.kontrakan_listings l
  left join public.partner_profiles pp on pp.id = l.owner_id
  where l.id = new.listing_id;
  if v_price is null then
    raise exception 'Listing kontrakan tidak ditemukan.';
  end if;
  if v_owner_user is not null and v_owner_user = new.renter_id then
    raise exception 'Anda tidak bisa menyewa kontrakan Anda sendiri.';
  end if;
  v_fee := case
    when v_price <= 500000 then 20000
    when v_price <= 1000000 then 30000
    else 50000
  end;
  new.rent_amount := v_price;
  new.service_fee := v_fee;
  new.owner_amount := v_price - v_fee;
  new.survey_proposed_at := null;
  new.survey_proposed_by := null;
  new.survey_agreed_at := null;
  return new;
end;
$$;
drop trigger if exists kontrakan_orders_insert_guard
  on public.kontrakan_orders;
create trigger kontrakan_orders_insert_guard
  before insert on public.kontrakan_orders
  for each row execute function public.guard_kontrakan_order_insert();

-- ----------------------------------------------------------------------------
-- 13. kontrakan_transition (K-2): salinan persis versi final 0039,
--     satu-satunya perubahan: aktor hanya auth.uid(), anon ditolak,
--     p_actor_id diabaikan (signature dipertahankan).
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.kontrakan_transition(p_order_id uuid, p_to_status text, p_actor_id uuid, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.kontrakan_orders;
  v_actor uuid;
  v_is_admin boolean;
  v_is_renter boolean;
  v_is_owner boolean;
begin
  select * into v_order
  from public.kontrakan_orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'Pesanan kontrakan tidak ditemukan.';
  end if;

  -- 0074 (K-2): aktor HANYA dari sesi login. p_actor_id dipertahankan
  -- di signature agar klien lama tidak pecah, tetapi DIABAIKAN —
  -- UUID bukan kredensial dan tidak boleh jadi jalan impersonasi.
  v_actor := auth.uid();
  if v_actor is null then
    raise exception 'Silakan masuk dulu.';
  end if;
  v_is_admin := exists (
    select 1 from public.users
    where id = v_actor and role = 'admin'
  );
  v_is_renter := v_order.renter_id = v_actor;
  v_is_owner := exists (
    select 1
    from public.kontrakan_listings l
    join public.partner_profiles pp on pp.id = l.owner_id
    where l.id = v_order.listing_id and pp.user_id = v_actor
  );

  if p_to_status = 'menunggu_konfirmasi' then
    if not v_is_renter
      or v_order.status not in ('menunggu_bayar', 'menunggu_pembayaran')
      or v_order.payment_method is not null then
      raise exception 'Tidak bisa menandai sudah bayar.';
    end if;
    update public.kontrakan_orders
    set status = 'menunggu_konfirmasi',
        payment_method = 'qris',
        transfer_claimed_at = now(),
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'terbayar_ditahan' then
    if not v_is_admin then
      raise exception 'Hanya admin yang bisa mengonfirmasi pembayaran.';
    end if;
    if v_order.status = 'menunggu_konfirmasi' then
      update public.kontrakan_orders
      set status = 'terbayar_ditahan',
          paid_at = now(),
          updated_at = now()
      where id = p_order_id;
    else
      raise exception 'Pembayaran pesanan ini tidak bisa dikonfirmasi.';
    end if;

  elsif p_to_status in (
    'konfirmasi_tunai_pemilik_penyewa',
    'konfirmasi_tunai_pemilik_pemilik'
  ) then
    if v_order.status <> 'menunggu_pembayaran'
      or coalesce(v_order.payment_method, 'tunai_pemilik')
         <> 'tunai_pemilik' then
      raise exception
        'Bayar langsung ke pemilik hanya saat serah terima kunci setelah survei cocok.';
    end if;
    if p_to_status = 'konfirmasi_tunai_pemilik_penyewa' then
      if not v_is_renter then
        raise exception 'Hanya penyewa yang bisa mengonfirmasi pembayaran tunai ini.';
      end if;
      update public.kontrakan_orders
      set renter_cash_confirmed_at = coalesce(
            renter_cash_confirmed_at, now()),
          payment_method = 'tunai_pemilik',
          status = case
            when owner_cash_confirmed_at is not null
             and handover_photo_url is not null
            then 'menunggu_verifikasi_serah_terima'
            else status end,
          updated_at = now()
      where id = p_order_id;
    else
      if not v_is_owner then
        raise exception 'Hanya pemilik yang bisa mengonfirmasi penerimaan tunai ini.';
      end if;
      update public.kontrakan_orders
      set owner_cash_confirmed_at = coalesce(
            owner_cash_confirmed_at, now()),
          payment_method = 'tunai_pemilik',
          status = case
            when renter_cash_confirmed_at is not null
             and handover_photo_url is not null
            then 'menunggu_verifikasi_serah_terima'
            else status end,
          updated_at = now()
      where id = p_order_id;
    end if;

  elsif p_to_status = 'selesai' then
    if not v_is_admin
      or v_order.status <> 'menunggu_verifikasi_serah_terima'
      or v_order.renter_cash_confirmed_at is null
      or v_order.owner_cash_confirmed_at is null
      or v_order.handover_photo_url is null then
      raise exception 'Serah terima belum lengkap untuk diverifikasi.';
    end if;
    update public.kontrakan_orders
    set status = 'selesai',
        paid_at = coalesce(paid_at, now()),
        handover_verified_at = now(),
        fee_due_at = now()
          + make_interval(days => public.kontrakan_fee_grace_days()),
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'fee_lunas' then
    if not v_is_admin
      or v_order.status <> 'selesai'
      or v_order.payment_method <> 'tunai_pemilik'
      or v_order.fee_paid_at is not null then
      raise exception 'Biaya layanan pesanan ini tidak bisa ditandai lunas.';
    end if;
    update public.kontrakan_orders
    set fee_paid_at = now(),
        fee_paid_note = p_note,
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'menunggu_pembayaran' then
    if not v_is_renter or v_order.status <> 'menunggu_survei' then
      raise exception 'Survei belum selesai, belum bisa lanjut bayar.';
    end if;
    update public.kontrakan_orders
    set status = case when v_order.paid_at is not null
                      then 'terbayar_ditahan'
                      else 'menunggu_pembayaran' end,
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'survei_tidak_cocok' then
    if not v_is_renter or v_order.status <> 'menunggu_survei' then
      raise exception 'Survei belum selesai, tidak bisa ditolak.';
    end if;
    update public.kontrakan_orders
    set status = case when v_order.paid_at is not null
                      then 'survei_tidak_cocok'
                      else 'batal' end,
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'batal' then
    if not v_is_renter
      or v_order.status not in (
        'menunggu_bayar', 'menunggu_pembayaran', 'menunggu_survei'
      )
      or v_order.paid_at is not null
      or v_order.renter_cash_confirmed_at is not null
      or v_order.owner_cash_confirmed_at is not null then
      raise exception 'Pesanan ini tidak bisa dibatalkan.';
    end if;
    update public.kontrakan_orders
    set status = 'batal', updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'refund' then
    if not v_is_admin
      or v_order.status not in (
        'survei_tidak_cocok', 'terbayar_ditahan', 'deal'
      )
      or v_order.paid_at is null then
      raise exception 'Tidak bisa menandai refund selesai.';
    end if;
    update public.kontrakan_orders
    set status = 'refund',
        refunded_at = now(),
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'dana_diteruskan' then
    if not v_is_admin
      or v_order.status not in ('terbayar_ditahan', 'deal')
      or v_order.paid_at is null then
      raise exception 'Dana hanya bisa diteruskan setelah terbayar.';
    end if;
    update public.kontrakan_orders
    set status = 'dana_diteruskan',
        payout_at = now(),
        payout_note = p_note,
        updated_at = now()
    where id = p_order_id;

  else
    raise exception 'Status tidak dikenal: %', p_to_status;
  end if;
end;
$function$;

-- ----------------------------------------------------------------------------
-- 14. confirm_cash_payment (K-5): salinan persis versi final 0042
--     + penolakan mitra = pelanggan dan anon.
-- ----------------------------------------------------------------------------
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
     and v_partner_user = v_booking.customer_id then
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

-- ----------------------------------------------------------------------------
-- 15. laundry_transition (T-7): salinan persis versi final 0049
--     + klaim kurir/antar balik wajib terverifikasi + online.
-- ----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.laundry_transition(p_order_id uuid, p_action text, p_photo_url text DEFAULT NULL::text, p_actual_weight_kg numeric DEFAULT NULL::numeric, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_order public.laundry_orders;
  v_my_partner uuid;
  v_is_admin boolean;
  v_courier_ready boolean;
begin
  select * into v_order from public.laundry_orders
  where id = p_order_id for update;
  if not found then raise exception 'Pesanan laundry tidak ditemukan.'; end if;
  select id into v_my_partner from public.partner_profiles
  where user_id = auth.uid();
  v_is_admin := exists (select 1 from public.users
                        where id = auth.uid() and role = 'admin');
  -- 0074 (T-7): kurir yang mengambil tugas wajib mitra
  -- terverifikasi yang sedang online.
  select (verification_status = 'verified' and is_online)
    into v_courier_ready
  from public.partner_profiles where id = v_my_partner;
  v_courier_ready := coalesce(v_courier_ready, false);

  if p_action = 'claim_courier' then
    if v_my_partner is null then
      raise exception 'Hanya mitra yang bisa mengambil tugas kurir.';
    end if;
    if not v_courier_ready then
      raise exception 'Hanya mitra terverifikasi yang sedang online yang bisa mengambil tugas kurir.';
    end if;
    if v_order.status <> 'menunggu_kurir'
      or v_order.courier_partner_id is not null then
      raise exception 'Tugas kurir sudah diambil mitra lain.';
    end if;
    if v_my_partner = v_order.laundry_partner_id then
      raise exception 'Mitra laundry tidak bisa jadi kurir pesanannya sendiri.';
    end if;
    update public.laundry_orders
    set courier_partner_id = v_my_partner, updated_at = now()
    where id = p_order_id;

  elsif p_action = 'picked_up' then
    if v_my_partner is distinct from v_order.courier_partner_id then
      raise exception 'Hanya kurir pesanan ini yang bisa menandai dijemput.';
    end if;
    if v_order.status <> 'menunggu_kurir' then
      raise exception 'Status pesanan tidak sesuai.';
    end if;
    if coalesce(p_photo_url, '') = '' then
      raise exception 'Foto kantong dan timbangan wajib diunggah.';
    end if;
    update public.laundry_orders
    set status = 'dijemput', pickup_photo_url = p_photo_url,
        courier_pickup_done_at = now(), updated_at = now()
    where id = p_order_id;

  elsif p_action = 'weighed' then
    if v_my_partner is distinct from v_order.laundry_partner_id then
      raise exception 'Hanya mitra laundry pesanan ini.';
    end if;
    if v_order.status <> 'dijemput' then
      raise exception 'Status pesanan tidak sesuai.';
    end if;
    if coalesce(p_photo_url, '') = '' or p_actual_weight_kg is null
      or p_actual_weight_kg <= 0 then
      raise exception 'Foto timbangan dan berat asli wajib diisi.';
    end if;
    update public.laundry_orders
    set status = 'ditimbang', scale_photo_url = p_photo_url,
        actual_weight_kg = p_actual_weight_kg,
        laundry_amount = round(p_actual_weight_kg * price_per_kg)::int,
        updated_at = now()
    where id = p_order_id;

  elsif p_action in ('washing', 'ironing', 'ready') then
    if v_my_partner is distinct from v_order.laundry_partner_id then
      raise exception 'Hanya mitra laundry pesanan ini.';
    end if;
    if p_action = 'washing' and v_order.status = 'ditimbang' then
      update public.laundry_orders set status = 'dicuci',
        clothes_photo_url = coalesce(p_photo_url, clothes_photo_url),
        updated_at = now() where id = p_order_id;
    elsif p_action = 'ironing' and v_order.status = 'dicuci' then
      update public.laundry_orders set status = 'disetrika',
        updated_at = now() where id = p_order_id;
    elsif p_action = 'ready' and v_order.status = 'disetrika' then
      if coalesce(p_photo_url, '') = '' then
        raise exception 'Foto pakaian bersih berlabel wajib diunggah.';
      end if;
      update public.laundry_orders set status = 'siap_diantar',
        clean_photo_url = p_photo_url, updated_at = now()
      where id = p_order_id;
    else
      raise exception 'Status pesanan tidak sesuai.';
    end if;

  elsif p_action = 'returned' then
    if v_my_partner is distinct from v_order.courier_partner_id then
      raise exception 'Hanya kurir yang sama yang mengantar kembali.';
    end if;
    if v_order.status <> 'siap_diantar' then
      raise exception 'Status pesanan tidak sesuai.';
    end if;
    if coalesce(p_photo_url, '') = '' then
      raise exception 'Foto serah terima pakaian bersih wajib diunggah.';
    end if;
    update public.laundry_orders
    set status = 'diantar_kembali', handover_photo_url = p_photo_url,
        courier_return_done_at = now(), updated_at = now()
    where id = p_order_id;

  elsif p_action = 'customer_confirm' then
    if auth.uid() is distinct from v_order.customer_id then
      raise exception 'Hanya pelanggan pesanan ini.';
    end if;
    if v_order.status <> 'diantar_kembali' then
      raise exception 'Pakaian belum diantar kembali.';
    end if;
    update public.laundry_orders
    set status = 'selesai', customer_confirmed_at = now(),
        updated_at = now()
    where id = p_order_id;

  elsif p_action = 'reject_return' then
    if v_my_partner is distinct from v_order.courier_partner_id then
      raise exception 'Hanya kurir pesanan ini.';
    end if;
    if v_order.status not in ('siap_diantar', 'disetrika', 'dicuci',
                              'ditimbang', 'dijemput') then
      raise exception 'Status pesanan tidak sesuai.';
    end if;
    -- Sakit/motor rusak (note diawali 'darurat:') tanpa sanksi;
    -- tanpa alasan: upah antar balik hangus untuk pengganti.
    update public.laundry_orders
    set courier_partner_id = null,
        courier_forfeit_note = case
          when coalesce(p_note, '') like 'darurat:%' then p_note
          else 'Menolak antar balik tanpa alasan darurat — upah '
               'antar balik hangus untuk kurir pengganti. '
               || coalesce(p_note, '') end,
        status = case when status = 'siap_diantar'
                      then 'siap_diantar' else status end,
        updated_at = now()
    where id = p_order_id;

  elsif p_action = 'claim_return' then
    if v_my_partner is null
      or v_my_partner = v_order.laundry_partner_id then
      raise exception 'Hanya mitra kurir yang bisa mengambil antar balik.';
    end if;
    if not v_courier_ready then
      raise exception 'Hanya mitra terverifikasi yang sedang online yang bisa mengambil antar balik.';
    end if;
    if v_order.courier_partner_id is not null
      or v_order.status <> 'siap_diantar' then
      raise exception 'Tugas antar balik tidak tersedia.';
    end if;
    update public.laundry_orders
    set courier_partner_id = v_my_partner, updated_at = now()
    where id = p_order_id;

  elsif p_action in ('admin_pay_courier_pickup',
                     'admin_pay_courier_return',
                     'admin_pay_laundry') then
    if not v_is_admin then
      raise exception 'Hanya admin yang bisa menandai cair.';
    end if;
    if p_action = 'admin_pay_courier_pickup' then
      if v_order.courier_pickup_done_at is null
        or v_order.courier_pickup_paid_at is not null then
        raise exception 'Upah jemput belum bisa dicairkan.';
      end if;
      update public.laundry_orders
      set courier_pickup_paid_at = now(), updated_at = now()
      where id = p_order_id;
    elsif p_action = 'admin_pay_courier_return' then
      if v_order.courier_return_done_at is null
        or v_order.courier_return_paid_at is not null then
        raise exception 'Upah antar balik belum bisa dicairkan.';
      end if;
      update public.laundry_orders
      set courier_return_paid_at = now(), updated_at = now()
      where id = p_order_id;
    else
      if v_order.customer_confirmed_at is null
        or v_order.laundry_paid_at is not null then
        raise exception 'Upah laundry cair setelah pelanggan konfirmasi.';
      end if;
      update public.laundry_orders
      set laundry_paid_at = now(), updated_at = now()
      where id = p_order_id;
    end if;
  else
    raise exception 'Aksi tidak dikenal.';
  end if;
end;
$function$;

-- ----------------------------------------------------------------------------
-- 16. reassign_booking (K-6) ditulis ulang.
--     - Aktor: pelanggan pemilik pesanan, admin, atau mitra pemilik
--       pesanan yang baru saja menolaknya (status rejected) — jalur
--       aplikasi MITRA setelah Tolak. Anon dan pihak lain ditolak.
--     - Status: pending, atau rejected (mitra menolak) yang
--       dihidupkan kembali jadi pending untuk pengganti. Pesanan
--       cancelled TIDAK dihidupkan (bisa jadi pelanggan sendiri
--       yang membatalkan).
--     - Pengganti: layanan yang sama, mitra terverifikasi + online
--       + lengkap (nomor HP terisi + punya rekening pencairan),
--       bukan mitra lama, bukan pelanggan sendiri, cocok aturan
--       gender layanan (0044). Urutan: terdekat dari titik pesanan
--       bila koordinat ada, selain itu rating tertinggi.
--     - Harga mengikuti layanan pengganti: harga satuan pengganti
--       * quantity; fee/komisi/bagian mitra dihitung ulang rumus
--       server. Baris pembayaran belum lunas disesuaikan nominalnya.
--     - no_response_count mitra lama HANYA naik bila p_reason
--       'no_response' (tidak merespons sampai tenggat). Penolakan
--       beralasan ('rejected') dan panggilan lama tanpa alasan
--       tidak menaikkan hitungan.
--     Signature lama (uuid) diganti (uuid, text default null):
--     panggilan 1 argumen klien lama tetap jalan.
-- ----------------------------------------------------------------------------
drop function if exists public.reassign_booking(uuid);
create or replace function public.reassign_booking(
  p_booking uuid,
  p_reason text default null
)
returns uuid
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_booking public.bookings%rowtype;
  v_actor uuid := auth.uid();
  v_is_admin boolean;
  v_service_id uuid;
  v_gender_required boolean;
  v_customer_gender text;
  v_next_partner uuid;
  v_next_service uuid;
  v_next_user uuid;
  v_unit_price int;
  v_service_price int;
  v_fee int;
  v_fee_raw text;
  v_rate numeric;
  v_commission int;
  v_total int;
begin
  if v_actor is null then
    raise exception 'Silakan masuk dulu.';
  end if;
  select * into v_booking
  from public.bookings where id = p_booking for update;
  if not found then
    raise exception 'Pesanan tidak ditemukan.';
  end if;
  v_is_admin := public.is_admin();
  if v_booking.customer_id is distinct from v_actor
     and not v_is_admin
     and not (
       v_booking.status = 'rejected'
       and exists (
         select 1 from public.partner_profiles pp
         where pp.id = v_booking.partner_id and pp.user_id = v_actor
       )
     ) then
    raise exception 'Hanya pelanggan pemilik pesanan, admin, atau mitra yang menolak pesanan ini yang bisa mencarikan mitra pengganti.';
  end if;
  if v_booking.status not in ('pending', 'rejected') then
    raise exception 'Mitra pengganti hanya untuk pesanan yang menunggu atau ditolak mitra.';
  end if;

  select ps.service_id, coalesce(s.gender_match_required, false)
    into v_service_id, v_gender_required
  from public.partner_services ps
  join public.services s on s.id = ps.service_id
  where ps.id = v_booking.partner_service_id;
  if v_service_id is null then
    raise exception 'Layanan pesanan tidak ditemukan.';
  end if;
  select gender into v_customer_gender
  from public.users where id = v_booking.customer_id;

  select ps.partner_id, ps.id, pp.user_id, ps.price
    into v_next_partner, v_next_service, v_next_user, v_unit_price
  from public.partner_services ps
  join public.partner_profiles pp on pp.id = ps.partner_id
  join public.users pu on pu.id = pp.user_id
  where ps.service_id = v_service_id
    and ps.partner_id <> v_booking.partner_id
    and pp.user_id <> v_booking.customer_id
    and ps.is_available
    and ps.deleted_at is null
    and ps.archived_at is null
    and pp.verification_status = 'verified'
    and pp.is_online
    and pu.phone is not null and btrim(pu.phone) <> ''
    and exists (
      select 1 from public.partner_payout_accounts pa
      where pa.partner_id = pp.id
    )
    and (
      not v_gender_required
      or coalesce(pp.accepted_customer_gender, 'all') = 'all'
      or pp.accepted_customer_gender = v_customer_gender
    )
  order by
    case
      when v_booking.latitude is not null
       and v_booking.longitude is not null
       and pp.base_lat is not null
       and pp.base_lng is not null
      then 6371 * acos(least(1, greatest(-1,
        sin(radians(v_booking.latitude)) * sin(radians(pp.base_lat)) +
        cos(radians(v_booking.latitude)) * cos(radians(pp.base_lat)) *
        cos(radians(v_booking.longitude - pp.base_lng))
      )))
    end asc nulls last,
    pp.rating_avg desc,
    pp.rating_count desc,
    pp.no_response_count asc
  limit 1;

  if v_next_partner is null then
    return null;
  end if;

  -- Harga layanan pengganti (rumus server yang sama dengan guard).
  v_service_price := v_unit_price * greatest(v_booking.quantity, 1);
  select value into v_fee_raw from public.platform_settings
  where key = 'service_fee_default';
  if v_fee_raw is null then
    v_fee := 0;
  elsif v_fee_raw !~ '^[0-9]+$' then
    raise exception 'SEWAAN: service_fee_default tidak valid (%) — harus integer >= 0', v_fee_raw;
  else
    v_fee := v_fee_raw::int;
  end if;
  v_rate := public.get_commission_rate();
  v_total := v_service_price + v_fee;
  v_commission := round((v_service_price + v_fee) * v_rate / 100)::int;

  if exists (
    select 1 from public.payments
    where booking_id = p_booking and status = 'paid'
  ) then
    raise exception 'Pesanan sudah lunas, mitra tidak bisa diganti.';
  end if;

  -- Flag internal agar guard update bookings/payments mengizinkan
  -- perubahan status/harga lewat RPC ini (pola transition_booking).
  perform set_config('sewaan.internal_update', 'true', true);

  if coalesce(p_reason, '') = 'no_response' then
    update public.partner_profiles
       set no_response_count = no_response_count + 1
     where id = v_booking.partner_id;
  end if;

  update public.bookings
     set partner_id = v_next_partner,
         partner_service_id = v_next_service,
         service_price = v_service_price,
         service_fee = v_fee,
         total_price = v_total,
         commission_amount = v_commission,
         partner_amount = v_total - v_commission,
         status = 'pending',
         cancel_reason = null,
         cancelled_by = null,
         reassigned_count = reassigned_count + 1,
         updated_at = now()
   where id = p_booking;

  -- Nominal pembayaran yang belum lunas mengikuti total baru.
  -- Klaim bayar yang sudah masuk tetap tercatat; admin mencocokkan
  -- selisihnya manual saat konfirmasi (QRIS statis).
  update public.payments
     set amount = v_total, updated_at = now()
   where booking_id = p_booking and status <> 'paid';

  insert into public.notifications
    (user_id, booking_id, title, body, type)
  values
    (v_next_user, p_booking,
     'Pesanan baru: ' || v_booking.booking_code,
     'Anda dipilih sebagai mitra pengganti. Buka aplikasi untuk '
     || 'melihat dan menerima pesanan ini.', 'booking'),
    (v_booking.customer_id, p_booking,
     'Mitra pengganti ditemukan: ' || v_booking.booking_code,
     'Pesanan Anda diteruskan ke mitra pengganti dengan harga '
     || 'layanan mitra tersebut. Lihat detail pesanan Anda.',
     'booking');

  return v_next_partner;
end;
$$;

-- ----------------------------------------------------------------------------
-- 17. laundry_couriers_online (T-7): hitung kurir sungguhan —
--     mitra terverifikasi + online yang punya layanan kurir aktif
--     (kategori kurir atau slug layanan kurir-*), bukan semua mitra
--     online.
-- ----------------------------------------------------------------------------
create or replace function public.laundry_couriers_online()
returns integer
language sql
stable
security definer
set search_path to ''
as $$
  select count(distinct pp.id)::int
  from public.partner_profiles pp
  join public.partner_services ps on ps.partner_id = pp.id
  join public.services s on s.id = ps.service_id
  left join public.categories c on c.id = s.category_id
  where pp.is_online = true
    and pp.verification_status = 'verified'
    and ps.is_available
    and ps.deleted_at is null
    and ps.archived_at is null
    and (c.slug = 'kurir' or s.slug like 'kurir%');
$$;

-- ----------------------------------------------------------------------------
-- 18. nearest_partners (T-12): wajib login, jarak dibulatkan
--     1 desimal (oracle triangulasi ditutup). Ditulis ulang dari
--     0011; kolom hasil sama persis agar klien tidak pecah.
-- ----------------------------------------------------------------------------
create or replace function public.nearest_partners(
  p_lat numeric,
  p_lng numeric,
  p_limit integer default 20
)
returns table (
  id uuid,
  display_name text,
  bio text,
  verification_status text,
  is_online boolean,
  rating_avg numeric,
  rating_count integer,
  total_jobs integer,
  lat_public numeric,
  lng_public numeric,
  created_at timestamptz,
  distance_km double precision
)
language plpgsql
stable
security definer
set search_path to ''
as $$
begin
  if auth.uid() is null then
    raise exception 'Silakan masuk dulu.';
  end if;
  return query
  select
    p.id, p.display_name, p.bio, p.verification_status::text,
    p.is_online, p.rating_avg, p.rating_count, p.total_jobs,
    round(p.base_lat, 2) as lat_public,
    round(p.base_lng, 2) as lng_public,
    p.created_at,
    round((6371 * acos(least(1, greatest(-1,
      sin(radians(p_lat)) * sin(radians(p.base_lat)) +
      cos(radians(p_lat)) * cos(radians(p.base_lat)) *
      cos(radians(p_lng - p.base_lng))
    ))))::numeric, 1)::double precision as distance_km
  from public.partner_profiles p
  where p.verification_status = 'verified'
    and p.base_lat is not null
    and p.base_lng is not null
  order by distance_km asc
  limit least(greatest(p_limit, 1), 50);
end;
$$;

-- ----------------------------------------------------------------------------
-- 19. Policy laundry_select (K-4): klausa publik menunggu_kurir
--     dihapus. Yang boleh membaca: pelanggan pemilik, mitra laundry
--     pesanan, kurir pesanan, admin, dan mitra terverifikasi untuk
--     tugas kurir yang tersedia (menunggu_kurir, atau siap_diantar
--     yang kurirnya kosong). Klien mitra memuat orders() lalu
--     menyaring di UI — alur itu tetap berfungsi. Sisa risiko:
--     alamat penuh terlihat mitra terverifikasi (lihat kepala file).
-- ----------------------------------------------------------------------------
drop policy if exists laundry_select on public.laundry_orders;
create policy laundry_select on public.laundry_orders
  for select to authenticated
  using (
    customer_id = auth.uid()
    or laundry_partner_id in (
      select id from public.partner_profiles where user_id = auth.uid()
    )
    or courier_partner_id in (
      select id from public.partner_profiles where user_id = auth.uid()
    )
    or public.is_admin()
    or (
      (status = 'menunggu_kurir'
       or (status = 'siap_diantar' and courier_partner_id is null))
      and exists (
        select 1 from public.partner_profiles pp
        where pp.user_id = auth.uid()
          and pp.verification_status = 'verified'
      )
    )
  );

-- ----------------------------------------------------------------------------
-- 20. Policy reviews_select + service_areas_select (S-1): hanya
--     pengguna masuk. Aplikasi wajib login, klien tidak butuh anon.
-- ----------------------------------------------------------------------------
drop policy if exists reviews_select on public.reviews;
create policy reviews_select on public.reviews
  for select to authenticated
  using (deleted_at is null or public.is_admin());

drop policy if exists service_areas_select on public.service_areas;
create policy service_areas_select on public.service_areas
  for select to authenticated
  using (true);

-- ----------------------------------------------------------------------------
-- 21. Guard update chat_messages (T-3): peserta hanya boleh
--     mengubah read_at. Isi/pengirim/waktu pesan tidak bisa
--     ditulis ulang (jejak sengketa tetap bisa dipercaya).
-- ----------------------------------------------------------------------------
create or replace function public.guard_chat_message_update()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if public.is_service_role() or public.is_internal() then
    return new;
  end if;
  if new.id is distinct from old.id
     or new.conversation_id is distinct from old.conversation_id
     or new.sender_id is distinct from old.sender_id
     or new.sender_role is distinct from old.sender_role
     or new.body is distinct from old.body
     or new.created_at is distinct from old.created_at then
    raise exception 'Pesan chat tidak bisa diubah, hanya ditandai terbaca.';
  end if;
  return new;
end;
$$;
drop trigger if exists chat_messages_update_guard
  on public.chat_messages;
create trigger chat_messages_update_guard
  before update on public.chat_messages
  for each row execute function public.guard_chat_message_update();

-- ----------------------------------------------------------------------------
-- 22. Guard update conversations (T-3): peserta hanya boleh
--     mengubah last_message_at (diisi trigger pesan masuk).
--     Pihak lawan/jenis/pesanan percakapan tidak bisa diganti.
-- ----------------------------------------------------------------------------
create or replace function public.guard_conversation_update()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if public.is_service_role() or public.is_internal() then
    return new;
  end if;
  if new.id is distinct from old.id
     or new.kind is distinct from old.kind
     or new.customer_id is distinct from old.customer_id
     or new.partner_id is distinct from old.partner_id
     or new.booking_id is distinct from old.booking_id
     or new.kontrakan_order_id is distinct from old.kontrakan_order_id
     or new.created_at is distinct from old.created_at then
    raise exception 'Percakapan tidak bisa diubah pihak atau jenisnya.';
  end if;
  return new;
end;
$$;
drop trigger if exists conversations_update_guard
  on public.conversations;
create trigger conversations_update_guard
  before update on public.conversations
  for each row execute function public.guard_conversation_update();

-- ----------------------------------------------------------------------------
-- 23. Guard peringatan darurat mitra (S-7).
--     INSERT non-admin: status active, kolom penyelesaian kosong.
--     UPDATE: admin bebas. Mitra pemilik hanya boleh membatalkan
--     peringatannya sendiri (situasi sudah aman) — resolved_by
--     DIPAKSA id dirinya sendiri dan resolved_at waktu server,
--     sehingga tidak bisa tampak diselesaikan admin/orang lain;
--     kolom lain (mitra/pesanan/lokasi) tidak bisa diubah.
-- ----------------------------------------------------------------------------
create or replace function public.guard_emergency_alert_insert()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  new.status := 'active';
  new.resolved_at := null;
  new.resolved_by := null;
  new.resolution_note := null;
  return new;
end;
$$;
drop trigger if exists partner_emergency_alerts_insert_guard
  on public.partner_emergency_alerts;
create trigger partner_emergency_alerts_insert_guard
  before insert on public.partner_emergency_alerts
  for each row execute function public.guard_emergency_alert_insert();

create or replace function public.guard_emergency_alert_update()
returns trigger
language plpgsql
security definer
set search_path to ''
as $$
declare
  v_owner_user uuid;
begin
  if public.is_admin() or public.is_service_role()
     or public.is_internal() then
    return new;
  end if;
  select user_id into v_owner_user
  from public.partner_profiles where id = old.partner_id;
  if auth.uid() is null or v_owner_user is distinct from auth.uid() then
    raise exception 'Hanya admin atau mitra pemilik peringatan ini.';
  end if;
  if new.id is distinct from old.id
     or new.partner_id is distinct from old.partner_id
     or new.booking_id is distinct from old.booking_id
     or new.lat is distinct from old.lat
     or new.lng is distinct from old.lng
     or new.created_at is distinct from old.created_at then
    raise exception 'Isi peringatan darurat tidak bisa diubah.';
  end if;
  if old.status <> 'active' or new.status <> 'resolved' then
    raise exception 'Peringatan hanya bisa dibatalkan saat masih aktif.';
  end if;
  new.resolved_by := auth.uid();
  new.resolved_at := now();
  return new;
end;
$$;
drop trigger if exists partner_emergency_alerts_update_guard
  on public.partner_emergency_alerts;
create trigger partner_emergency_alerts_update_guard
  before update on public.partner_emergency_alerts
  for each row execute function public.guard_emergency_alert_update();

-- ----------------------------------------------------------------------------
-- 24. Storage (T-9, T-6): batas ukuran + mime gambar semua bucket.
--     Dokumen/bukti/avatar 5 MB, foto 10 MB. Bucket
--     booking_house_photos SENGAJA belum diprivatkan (lihat kepala
--     file: klien signed URL dulu).
-- ----------------------------------------------------------------------------
update storage.buckets
   set file_size_limit = 5242880,
       allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp']
 where id in ('partner_docs', 'payment_proofs', 'avatars');
update storage.buckets
   set file_size_limit = 10485760,
       allowed_mime_types = array['image/jpeg', 'image/png', 'image/webp']
 where id in ('category_images', 'service_images', 'banner_images',
              'kontrakan_photos', 'booking_house_photos',
              'booking_photos', 'partner_gallery');

-- Policy partner_docs: folder pertama path wajib id profil mitra
-- milik pengunggah (<partner_profile_id>/ktp.jpg) — menutup
-- squatting path dokumen mitra lain.
drop policy if exists partner_docs_insert on storage.objects;
create policy partner_docs_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'partner_docs'
    and owner_id = auth.uid()::text
    and (storage.foldername(name))[1] in (
      select id::text from public.partner_profiles
      where user_id = auth.uid()
    )
  );
drop policy if exists partner_docs_update on storage.objects;
create policy partner_docs_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'partner_docs'
    and (owner_id = auth.uid()::text or public.is_admin())
  )
  with check (
    bucket_id = 'partner_docs'
    and (
      public.is_admin()
      or (
        owner_id = auth.uid()::text
        and (storage.foldername(name))[1] in (
          select id::text from public.partner_profiles
          where user_id = auth.uid()
        )
      )
    )
  );

-- Policy avatars: folder pertama path wajib uid pengunggah
-- (<uid>/avatar.jpg).
drop policy if exists avatars_insert on storage.objects;
create policy avatars_insert on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'avatars'
    and owner_id = auth.uid()::text
    and (storage.foldername(name))[1] = auth.uid()::text
  );
drop policy if exists avatars_update on storage.objects;
create policy avatars_update on storage.objects
  for update to authenticated
  using (
    bucket_id = 'avatars' and owner_id = auth.uid()::text
  )
  with check (
    bucket_id = 'avatars'
    and owner_id = auth.uid()::text
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- ----------------------------------------------------------------------------
-- 25. search_path dua fungsi trigger invoker (R-2).
-- ----------------------------------------------------------------------------
alter function public.update_conversation_last_message_at()
  set search_path to 'public';
alter function public.kontrakan_order_initial_status()
  set search_path to 'public';

-- ----------------------------------------------------------------------------
-- 26. EXECUTE RPC non-publik (3.4 audit): cabut dari PUBLIC,
--     berikan ke authenticated (+ service_role untuk proses
--     server). Signature persis dari migrasi final tiap fungsi.
-- ----------------------------------------------------------------------------
revoke execute on function public.kontrakan_transition(uuid, text, uuid, text) from public;
grant execute on function public.kontrakan_transition(uuid, text, uuid, text) to authenticated, service_role;
revoke execute on function public.reassign_booking(uuid, text) from public;
grant execute on function public.reassign_booking(uuid, text) to authenticated, service_role;
revoke execute on function public.confirm_cash_payment(uuid) from public;
grant execute on function public.confirm_cash_payment(uuid) to authenticated, service_role;
revoke execute on function public.admin_mark_cash_paid(uuid, text) from public;
grant execute on function public.admin_mark_cash_paid(uuid, text) to authenticated, service_role;
revoke execute on function public.admin_mark_booking_payout(uuid, text) from public;
grant execute on function public.admin_mark_booking_payout(uuid, text) to authenticated, service_role;
revoke execute on function public.laundry_transition(uuid, text, text, numeric, text) from public;
grant execute on function public.laundry_transition(uuid, text, text, numeric, text) to authenticated, service_role;
revoke execute on function public.booked_customer_names(uuid[]) from public;
grant execute on function public.booked_customer_names(uuid[]) to authenticated, service_role;
revoke execute on function public.customer_completed_orders_count(uuid) from public;
grant execute on function public.customer_completed_orders_count(uuid) to authenticated, service_role;
revoke execute on function public.laundry_couriers_online() from public;
grant execute on function public.laundry_couriers_online() to authenticated, service_role;
revoke execute on function public.nearest_partners(numeric, numeric, integer) from public;
grant execute on function public.nearest_partners(numeric, numeric, integer) to authenticated, service_role;

-- Fungsi guard baru: bukan RPC publik. EXECUTE diberikan ke peran
-- API agar trigger tetap jalan untuk penulis sah; fungsi trigger
-- tidak bisa dipanggil sebagai RPC biasa (mengembalikan trigger).
revoke execute on function public.guard_partner_profile_insert() from public;
revoke execute on function public.guard_partner_document_insert() from public;
revoke execute on function public.guard_payout_account_insert() from public;
revoke execute on function public.guard_customer_profile_insert() from public;
revoke execute on function public.guard_complaint_insert() from public;
revoke execute on function public.guard_review_insert() from public;
revoke execute on function public.guard_review_update() from public;
revoke execute on function public.guard_booking_insert() from public;
revoke execute on function public.guard_payment_insert() from public;
revoke execute on function public.guard_wallet_tx_insert() from public;
revoke execute on function public.guard_laundry_insert() from public;
revoke execute on function public.guard_kontrakan_order_insert() from public;
revoke execute on function public.guard_chat_message_update() from public;
revoke execute on function public.guard_conversation_update() from public;
revoke execute on function public.guard_emergency_alert_insert() from public;
revoke execute on function public.guard_emergency_alert_update() from public;
grant execute on function public.guard_partner_profile_insert() to anon, authenticated, service_role;
grant execute on function public.guard_partner_document_insert() to anon, authenticated, service_role;
grant execute on function public.guard_payout_account_insert() to anon, authenticated, service_role;
grant execute on function public.guard_customer_profile_insert() to anon, authenticated, service_role;
grant execute on function public.guard_complaint_insert() to anon, authenticated, service_role;
grant execute on function public.guard_review_insert() to anon, authenticated, service_role;
grant execute on function public.guard_review_update() to anon, authenticated, service_role;
grant execute on function public.guard_booking_insert() to anon, authenticated, service_role;
grant execute on function public.guard_payment_insert() to anon, authenticated, service_role;
grant execute on function public.guard_wallet_tx_insert() to anon, authenticated, service_role;
grant execute on function public.guard_laundry_insert() to anon, authenticated, service_role;
grant execute on function public.guard_kontrakan_order_insert() to anon, authenticated, service_role;
grant execute on function public.guard_chat_message_update() to anon, authenticated, service_role;
grant execute on function public.guard_conversation_update() to anon, authenticated, service_role;
grant execute on function public.guard_emergency_alert_insert() to anon, authenticated, service_role;
grant execute on function public.guard_emergency_alert_update() to anon, authenticated, service_role;

-- Selesai 0074. Belum diterapkan ke cloud — uji lokal dulu,
-- lalu run-push-0074.sh atas persetujuan Riki.
