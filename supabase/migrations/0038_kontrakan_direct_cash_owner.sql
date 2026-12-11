-- SEWAAN — Migrasi 0038: bayar tunai langsung ke pemilik saat
-- serah terima kunci (paket kepercayaan kontrakan dikunci Riki
-- 11 Des 2026 18:40 WIB, melengkapi alur 0037).
--
-- Pilihan bayar setelah survei cocok kini tiga:
--   (a) Tunai ke Admin — ditahan sampai serah terima kunci (0037).
--   (b) QRIS — ditahan sampai serah terima kunci (0037).
--   (c) Tunai langsung ke pemilik SAAT serah terima kunci.
--
-- Mekanisme (c), admin tidak hadir fisik:
--   - Penyewa konfirmasi di aplikasi: "Saya sudah bayar tunai ke
--     pemilik" (renter_cash_confirmed_at).
--   - Pemilik konfirmasi: "Saya sudah terima uang dan serahkan
--     kunci" (owner_cash_confirmed_at).
--   - Foto serah terima kunci / kwitansi diunggah dari lokasi
--     (handover_photo_url, salah satu pihak).
--   - Dua konfirmasi + foto -> menunggu_verifikasi_serah_terima;
--     admin memverifikasi dari dashboard -> selesai. Satu pihak
--     saja TIDAK menyelesaikan pesanan; menggantung = admin
--     menengahi via chat.
--   - Biaya layanan pemilik (bertingkat 20/30/50rb) dibayar ke
--     admin maks 1x24 jam sejak verifikasi; lewat itu listing
--     pemilik DIBEKUKAN (tidak tampil publik + tidak bisa dipesan)
--     sampai admin mencatat pelunasan (fee_paid_at).
--
-- Batas tegas: (c) hanya setelah survei cocok (dari
-- menunggu_pembayaran), tukar uang-kunci bersamaan, tercatat di
-- aplikasi. Tanpa uang ditahan = tanpa refund SEWAAN; perlindungan
-- berupa pencegahan (survei dulu, pemilik terverifikasi KTP).
-- Sekali jalur (c) dimulai, jalur (a)/(b) tertutup untuk pesanan
-- itu (dan sebaliknya), supaya tidak ada pembayaran ganda.

alter table public.kontrakan_orders
  add column if not exists renter_cash_confirmed_at timestamptz,
  add column if not exists owner_cash_confirmed_at timestamptz,
  add column if not exists handover_photo_url text,
  add column if not exists handover_verified_at timestamptz,
  add column if not exists fee_paid_at timestamptz,
  add column if not exists fee_paid_note text;

alter table public.kontrakan_orders
  drop constraint if exists kontrakan_orders_payment_method_check;
alter table public.kontrakan_orders
  add constraint kontrakan_orders_payment_method_check
  check (payment_method in ('tunai_admin', 'qris', 'tunai_pemilik'));

alter table public.kontrakan_orders
  drop constraint if exists kontrakan_orders_status_check;
alter table public.kontrakan_orders
  add constraint kontrakan_orders_status_check check (status in (
    'menunggu_bayar', 'menunggu_konfirmasi', 'menunggu_survei',
    'menunggu_pembayaran', 'terbayar_ditahan',
    'menunggu_verifikasi_serah_terima', 'selesai',
    'deal', 'survei_tidak_cocok', 'refund', 'dana_diteruskan', 'batal'
  ));

-- Trigger status awal (0037) diperluas: kolom jalur tunai ke
-- pemilik juga dikosongkan saat pesanan dibuat.
create or replace function public.kontrakan_order_initial_status()
  returns trigger
  language plpgsql
as $$
begin
  new.status := case when new.flow = 'survey'
                     then 'menunggu_survei'
                     else 'menunggu_bayar' end;
  new.payment_method := null;
  new.transfer_claimed_at := null;
  new.paid_at := null;
  new.refunded_at := null;
  new.payout_at := null;
  new.payout_note := null;
  new.renter_cash_confirmed_at := null;
  new.owner_cash_confirmed_at := null;
  new.handover_photo_url := null;
  new.handover_verified_at := null;
  new.fee_paid_at := null;
  new.fee_paid_note := null;
  return new;
end;
$$;

-- Pemilik listing punya biaya layanan tunai-pemilik yang lewat
-- 1x24 jam belum lunas? Dipakai membekukan listing.
create or replace function public.kontrakan_owner_fee_overdue(
  p_owner_profile_id uuid
) returns boolean
  language sql stable security definer set search_path = public
as $$
  select exists (
    select 1
    from public.kontrakan_orders o
    join public.kontrakan_listings l on l.id = o.listing_id
    where l.owner_id = p_owner_profile_id
      and o.payment_method = 'tunai_pemilik'
      and o.status = 'selesai'
      and o.fee_paid_at is null
      and o.handover_verified_at < now() - interval '24 hours'
  );
$$;

-- Listing beku tidak tampil publik (pemilik + admin tetap melihat)
-- dan tidak bisa dipesan.
drop policy if exists "kontrakan_listings_read" on public.kontrakan_listings;
create policy "kontrakan_listings_read" on public.kontrakan_listings
  for select using (
    (is_active and not public.kontrakan_owner_fee_overdue(owner_id))
    or exists (
      select 1 from public.partner_profiles pp
      where pp.id = owner_id and pp.user_id = auth.uid()
    )
    or exists (
      select 1 from public.users u
      where u.id = auth.uid() and u.role = 'admin'
    )
  );

drop policy if exists "kontrakan_orders_insert_renter"
  on public.kontrakan_orders;
create policy "kontrakan_orders_insert_renter"
  on public.kontrakan_orders
  for insert with check (
    renter_id = auth.uid()
    and exists (
      select 1 from public.kontrakan_listings l
      where l.id = listing_id
        and l.is_active
        and not public.kontrakan_owner_fee_overdue(l.owner_id)
    )
  );

-- Foto serah terima: penyewa atau pemilik pesanan, hanya selama
-- jalur tunai-pemilik berjalan (menunggu pembayaran / verifikasi).
create or replace function public.kontrakan_set_handover_photo(
  p_order_id uuid,
  p_photo_url text
) returns void
  language plpgsql security definer set search_path = public
as $$
declare
  v_order public.kontrakan_orders;
  v_actor uuid := auth.uid();
  v_is_owner boolean;
begin
  select * into v_order
  from public.kontrakan_orders
  where id = p_order_id
  for update;
  if not found then
    raise exception 'Pesanan kontrakan tidak ditemukan.';
  end if;
  v_is_owner := exists (
    select 1
    from public.kontrakan_listings l
    join public.partner_profiles pp on pp.id = l.owner_id
    where l.id = v_order.listing_id and pp.user_id = v_actor
  );
  if v_actor is null
    or (v_order.renter_id <> v_actor and not v_is_owner) then
    raise exception 'Tidak berhak mengunggah foto pesanan ini.';
  end if;
  if v_order.status not in (
       'menunggu_pembayaran', 'menunggu_verifikasi_serah_terima'
     )
     or coalesce(v_order.payment_method, 'tunai_pemilik')
        <> 'tunai_pemilik' then
    raise exception 'Foto serah terima hanya untuk jalur tunai ke pemilik.';
  end if;
  if p_photo_url is null or btrim(p_photo_url) = '' then
    raise exception 'Foto serah terima wajib diunggah.';
  end if;

  update public.kontrakan_orders
  set handover_photo_url = p_photo_url,
      payment_method = 'tunai_pemilik',
      status = case
        when renter_cash_confirmed_at is not null
         and owner_cash_confirmed_at is not null
        then 'menunggu_verifikasi_serah_terima'
        else status end,
      updated_at = now()
  where id = p_order_id;
end;
$$;

grant execute on function
  public.kontrakan_set_handover_photo(uuid, text)
  to authenticated;

-- Mesin status: versi 0037 + jalur tunai ke pemilik.
create or replace function public.kontrakan_transition(
  p_order_id uuid,
  p_to_status text,
  p_actor_id uuid,
  p_note text default null
) returns void
  language plpgsql
  security definer
  set search_path = public
as $$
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

  v_actor := coalesce(auth.uid(), p_actor_id);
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
    -- Penyewa: "Saya Sudah Bayar" via QRIS. Tertutup bila jalur
    -- tunai ke pemilik sudah dimulai.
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
    -- HANYA admin: QRIS terverifikasi / tunai diterima admin.
    -- Tertutup bila jalur tunai ke pemilik sudah dimulai.
    if not v_is_admin then
      raise exception 'Hanya admin yang bisa mengonfirmasi pembayaran.';
    end if;
    if v_order.status = 'menunggu_konfirmasi' then
      update public.kontrakan_orders
      set status = 'terbayar_ditahan',
          paid_at = now(),
          updated_at = now()
      where id = p_order_id;
    elsif v_order.status in ('menunggu_bayar', 'menunggu_pembayaran')
      and v_order.payment_method is null then
      update public.kontrakan_orders
      set status = 'terbayar_ditahan',
          payment_method = 'tunai_admin',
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
    -- Jalur (c): hanya setelah survei cocok. Masing-masing pihak
    -- mengonfirmasi bagiannya; dua konfirmasi + foto memajukan ke
    -- menunggu verifikasi admin. Satu pihak saja menggantung.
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
    -- Admin memverifikasi serah terima tunai ke pemilik (dua
    -- konfirmasi + foto). Biaya layanan pemilik mulai ditagih
    -- maks 1x24 jam dari sini.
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
        updated_at = now()
    where id = p_order_id;

  elsif p_to_status = 'fee_lunas' then
    -- Admin mencatat pelunasan biaya layanan pemilik (jalur
    -- tunai ke pemilik). Listing yang beku tampil lagi.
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
    -- Tidak bisa batal sendiri bila jalur tunai ke pemilik sudah
    -- ada konfirmasi (uang mungkin sudah bergerak) — admin
    -- menengahi.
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
    -- Refund hanya jalur uang ditahan SEWAAN. Jalur tunai ke
    -- pemilik tanpa uang ditahan = tanpa refund SEWAAN.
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
$$;

grant execute on function
  public.kontrakan_transition(uuid, text, uuid, text)
  to authenticated;
