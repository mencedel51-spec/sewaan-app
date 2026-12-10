-- ===========================================================================
-- SEWAAN — Migrasi 0022: Sewa Kontrakan (Phase 16, prioritas pertama
-- setelah antrean signing → Detail → banner → QRIS → pin, per keputusan
-- Riki 10 Des 2026 18:11 WIB).
--
-- Kontrakan adalah kategori RENTAL pertama (bukan jasa): pemilik memasang
-- listing di SEWAAN MITRA, penyewa membayar dulu di aplikasi TANPA tunai,
-- SEWAAN menahan dana sebagai escrow sampai survei/deal selesai.
--
-- Alur (DIKUNCI Riki 9 Des 2026 02:03/02:07 WIB + panduan mitra/pelanggan):
--   1. Pemilik isi listing: foto, deskripsi lengkap, harga, siap disurvei.
--   2. Penyewa pilih: 'survey' (survei dulu) atau 'direct' (bayar langsung).
--   3. Penyewa bayar via transfer manual (rekening platform_settings,
--      sama seperti transfer manual pesanan jasa) lalu ketuk
--      "Saya Sudah Transfer" → status menunggu_konfirmasi.
--   4. Admin konfirmasi pembayaran:
--        - flow 'survey'  → menunggu_survei
--        - flow 'direct'  → deal (langsung)
--   5a. Survei cocok (penyewa menyatakan) → deal.
--   5b. Survei tidak cocok (penyewa menyatakan) → survei_tidak_cocok,
--       lalu admin menandai refund selesai → refund (PENUN, tanpa potongan).
--   6. Deal → admin meneruskan dana ke pemilik secara MANUAL (oleh Riki),
--      dipotong biaya layanan berjenjang → dana_diteruskan.
--   Penyewa bisa membatalkan selama masih menunggu_bayar → batal.
--
-- Biaya layanan (DIKUNCI, dipotong dari PEMILIK, hanya pada deal pertama
-- lewat SEWAAN, hanya bila deal terjadi):
--   sewa s.d. Rp500.000        → Rp20.000
--   Rp500.001–Rp1.000.000      → Rp30.000
--   di atas Rp1.000.000        → Rp50.000
-- Snapshot fee + owner_amount disimpan di baris order saat dibuat.
--
-- TANPA deposit di v1. SEWAAN hanya wadah (perantara + escrow + putusan
-- refund), BUKAN penjamin kerusakan.
--
-- Status HANYA berubah lewat kontrakan_transition() (SECURITY DEFINER,
-- pola sama seperti transition_booking di migrasi 0003). TIDAK ADA
-- kebijakan UPDATE langsung pada kontrakan_orders: klien tidak bisa
-- mengubah status sendiri. RLS SELECT membatasi baris ke penyewa pemilik,
-- pemilik listing, dan admin.
-- ===========================================================================

-- ---------------------------------------------------------------------------
-- Tabel listing kontrakan
-- ---------------------------------------------------------------------------
create table if not exists public.kontrakan_listings (
  id uuid primary key default gen_random_uuid(),
  -- Pemilik = profil mitra (partner_profiles.id), konsisten dengan
  -- bookings.partner_id. Bukan user_id langsung.
  owner_id uuid not null references public.partner_profiles (id),
  title text not null check (char_length(btrim(title)) > 0),
  description text not null default '',
  -- Harga sewa (Rp, bilangan bulat). Periode: 'bulan' / 'tahun'.
  price integer not null check (price > 0),
  price_period text not null default 'bulan'
    check (price_period in ('bulan', 'tahun')),
  address text not null default '',
  -- URL publik foto-foto di bucket kontrakan_photos.
  photos text[] not null default '{}',
  survey_ready boolean not null default true,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.kontrakan_listings enable row level security;

-- Semua orang bisa membaca listing AKTIF (iklan publik, seperti layanan).
-- Pemilik melihat listingnya sendiri walau nonaktif; admin melihat semua.
drop policy if exists "kontrakan_listings_read" on public.kontrakan_listings;
create policy "kontrakan_listings_read" on public.kontrakan_listings
  for select using (
    is_active
    or exists (
      select 1 from public.partner_profiles pp
      where pp.id = owner_id and pp.user_id = auth.uid()
    )
    or exists (
      select 1 from public.users u
      where u.id = auth.uid() and u.role = 'admin'
    )
  );

-- Pasang listing: hanya mitra TERVERIFIKASI milik sendiri.
drop policy if exists "kontrakan_listings_insert_owner" on public.kontrakan_listings;
create policy "kontrakan_listings_insert_owner" on public.kontrakan_listings
  for insert with check (
    exists (
      select 1 from public.partner_profiles pp
      where pp.id = owner_id
        and pp.user_id = auth.uid()
        and pp.verification_status = 'verified'
    )
  );

-- Ubah/hapus listing: pemilik sendiri atau admin.
drop policy if exists "kontrakan_listings_update_owner_admin" on public.kontrakan_listings;
create policy "kontrakan_listings_update_owner_admin" on public.kontrakan_listings
  for update using (
    exists (
      select 1 from public.partner_profiles pp
      where pp.id = owner_id and pp.user_id = auth.uid()
    )
    or exists (
      select 1 from public.users u
      where u.id = auth.uid() and u.role = 'admin'
    )
  );

drop policy if exists "kontrakan_listings_delete_owner_admin" on public.kontrakan_listings;
create policy "kontrakan_listings_delete_owner_admin" on public.kontrakan_listings
  for delete using (
    exists (
      select 1 from public.partner_profiles pp
      where pp.id = owner_id and pp.user_id = auth.uid()
    )
    or exists (
      select 1 from public.users u
      where u.id = auth.uid() and u.role = 'admin'
    )
  );

-- ---------------------------------------------------------------------------
-- Tabel order kontrakan (escrow)
-- ---------------------------------------------------------------------------
create table if not exists public.kontrakan_orders (
  id uuid primary key default gen_random_uuid(),
  order_code text not null unique default (
    'KTN-' || to_char(now() at time zone 'Asia/Jakarta', 'YYYYMMDD')
    || '-' || upper(substr(gen_random_uuid()::text, 1, 4))
  ),
  listing_id uuid not null references public.kontrakan_listings (id),
  renter_id uuid not null references public.users (id),
  -- Snapshot saat order dibuat: harga listing, fee berjenjang, dan bagian
  -- pemilik (rent - fee). Fee TIDAK ditambahkan ke harga penyewa.
  rent_amount integer not null check (rent_amount > 0),
  service_fee integer not null check (service_fee >= 0),
  owner_amount integer not null check (owner_amount >= 0),
  flow text not null check (flow in ('survey', 'direct')),
  status text not null default 'menunggu_bayar' check (status in (
    'menunggu_bayar', 'menunggu_konfirmasi', 'menunggu_survei',
    'deal', 'survei_tidak_cocok', 'refund', 'dana_diteruskan', 'batal'
  )),
  transfer_claimed_at timestamptz,
  paid_at timestamptz,
  refunded_at timestamptz,
  payout_at timestamptz,
  -- Catatan admin saat meneruskan dana (mis. bukti transfer ke pemilik).
  payout_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.kontrakan_orders enable row level security;

-- Baca order: penyewa pemilik, pemilik listing, atau admin.
drop policy if exists "kontrakan_orders_read" on public.kontrakan_orders;
create policy "kontrakan_orders_read" on public.kontrakan_orders
  for select using (
    renter_id = auth.uid()
    or exists (
      select 1
      from public.kontrakan_listings l
      join public.partner_profiles pp on pp.id = l.owner_id
      where l.id = listing_id and pp.user_id = auth.uid()
    )
    or exists (
      select 1 from public.users u
      where u.id = auth.uid() and u.role = 'admin'
    )
  );

-- Buat order: penyewa untuk dirinya sendiri, listing harus aktif.
drop policy if exists "kontrakan_orders_insert_renter" on public.kontrakan_orders;
create policy "kontrakan_orders_insert_renter" on public.kontrakan_orders
  for insert with check (
    renter_id = auth.uid()
    and exists (
      select 1 from public.kontrakan_listings l
      where l.id = listing_id and l.is_active
    )
  );

-- TIDAK ADA kebijakan UPDATE pada kontrakan_orders: status hanya berubah
-- lewat kontrakan_transition() di bawah (SECURITY DEFINER). Klien yang
-- mencoba update langsung ditolak RLS.

-- ---------------------------------------------------------------------------
-- kontrakan_transition(): SATU-SATUNYA jalan perubahan status order.
-- Pola sama seperti transition_booking (migrasi 0003).
-- ---------------------------------------------------------------------------
create or replace function public.kontrakan_transition(
  p_order_id uuid,
  p_to_status text,
  p_actor_id uuid,
  p_note text default null
) returns void
  language plpgsql
  security definer
as $$
declare
  v_order public.kontrakan_orders;
  v_is_admin boolean;
  v_is_renter boolean;
begin
  select * into v_order
  from public.kontrakan_orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'Pesanan kontrakan tidak ditemukan.';
  end if;

  v_is_admin := exists (
    select 1 from public.users
    where id = p_actor_id and role = 'admin'
  );
  v_is_renter := v_order.renter_id = p_actor_id;

  if p_to_status = 'menunggu_konfirmasi' then
    -- Penyewa: "Saya Sudah Transfer" (hanya dari menunggu_bayar).
    if not v_is_renter or v_order.status <> 'menunggu_bayar' then
      raise exception 'Tidak bisa menandai sudah transfer.';
    end if;
    update public.kontrakan_orders
    set status = 'menunggu_konfirmasi',
        transfer_claimed_at = now(),
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'batal' then
    -- Penyewa membatalkan sebelum bayar.
    if not v_is_renter or v_order.status <> 'menunggu_bayar' then
      raise exception 'Pesanan ini tidak bisa dibatalkan.';
    end if;
    update public.kontrakan_orders
    set status = 'batal', updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'menunggu_survei' then
    -- Admin mengonfirmasi pembayaran, alur survei.
    if not v_is_admin
      or v_order.status <> 'menunggu_konfirmasi'
      or v_order.flow <> 'survey' then
      raise exception 'Tidak bisa mengonfirmasi pembayaran untuk survei.';
    end if;
    update public.kontrakan_orders
    set status = 'menunggu_survei',
        paid_at = now(),
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'deal' then
    -- Admin: alur langsung, pembayaran terkonfirmasi → deal.
    -- Penyewa: survei cocok → deal.
    if v_is_admin then
      if v_order.status <> 'menunggu_konfirmasi'
        or v_order.flow <> 'direct' then
        raise exception 'Tidak bisa mengonfirmasi deal langsung.';
      end if;
      update public.kontrakan_orders
      set status = 'deal',
          paid_at = now(),
          updated_at = now()
      where id = p_order_id;
    elsif v_is_renter then
      if v_order.status <> 'menunggu_survei' then
        raise exception 'Survei belum selesai, deal belum bisa disepakati.';
      end if;
      update public.kontrakan_orders
      set status = 'deal', updated_at = now()
      where id = p_order_id;
    else
      raise exception 'Tidak berhak menyepakati deal ini.';
    end if;

  elsif p_to_status = 'survei_tidak_cocok' then
    -- Penyewa: survei tidak cocok → menunggu refund penuh.
    if not v_is_renter or v_order.status <> 'menunggu_survei' then
      raise exception 'Survei belum selesai, tidak bisa ditolak.';
    end if;
    update public.kontrakan_orders
    set status = 'survei_tidak_cocok', updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'refund' then
    -- Admin menandai refund PENUH sudah dikembalikan ke penyewa.
    if not v_is_admin or v_order.status <> 'survei_tidak_cocok' then
      raise exception 'Tidak bisa menandai refund selesai.';
    end if;
    update public.kontrakan_orders
    set status = 'refund',
        refunded_at = now(),
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'dana_diteruskan' then
    -- Admin (Riki) meneruskan dana ke pemilik secara manual, dipotong fee.
    if not v_is_admin or v_order.status <> 'deal' then
      raise exception 'Dana hanya bisa diteruskan setelah deal.';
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
$$;

grant execute on function
  public.kontrakan_transition(uuid, text, uuid, text)
  to authenticated;

-- ---------------------------------------------------------------------------
-- Bucket foto kontrakan (baca publik; tulis pemilik ke foldernya sendiri).
-- Pola bucket sama seperti banner_images di migrasi 0016.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('kontrakan_photos', 'kontrakan_photos', true)
on conflict (id) do nothing;

drop policy if exists "kontrakan_photos_read_public" on storage.objects;
create policy "kontrakan_photos_read_public" on storage.objects
  for select using (bucket_id = 'kontrakan_photos');

drop policy if exists "kontrakan_photos_write_own_folder" on storage.objects;
create policy "kontrakan_photos_write_own_folder" on storage.objects
  for all
  using (
    bucket_id = 'kontrakan_photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'kontrakan_photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
