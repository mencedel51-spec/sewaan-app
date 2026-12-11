-- SEWAAN — Migrasi 0039: tenggat biaya layanan pemilik kontrakan
-- 3 hari, bisa diatur admin (keputusan Riki 11 Des 2026 19:06 WIB).
--
-- Selama perintisan masa tenggang 3 hari (bukan 1x24 jam). Nilai
-- disimpan di platform_settings 'kontrakan_fee_grace_days' dan
-- bisa diubah admin dari Admin Dashboard tanpa APK baru.
-- Tenggat tiap pesanan di-snapshot saat verifikasi serah terima
-- (fee_due_at), jadi memperketat pengaturan tidak mengubah
-- tenggat pesanan yang sudah berjalan. Lewat tenggat belum lunas
-- -> listing pemilik dibekukan; admin mencatat pelunasan ->
-- listing tampil lagi.

insert into public.platform_settings (key, value, description)
values (
  'kontrakan_fee_grace_days', '3',
  'Tenggat biaya layanan pemilik kontrakan jalur tunai ke pemilik (hari sejak verifikasi serah terima)'
)
on conflict (key) do nothing;

alter table public.kontrakan_orders
  add column if not exists fee_due_at timestamptz;

-- Backfill pesanan selesai yang sudah ada: verifikasi + 3 hari.
update public.kontrakan_orders
set fee_due_at = handover_verified_at + interval '3 days'
where status = 'selesai'
  and payment_method = 'tunai_pemilik'
  and fee_due_at is null
  and handover_verified_at is not null;

-- Trigger status awal ikut mengosongkan fee_due_at.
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
  new.fee_due_at := null;
  return new;
end;
$$;

create or replace function public.kontrakan_fee_grace_days()
  returns integer
  language sql stable security definer set search_path = public
as $$
  select least(30, greatest(1, coalesce(
    nullif((select value from public.platform_settings
            where key = 'kontrakan_fee_grace_days'), '')::integer,
    3
  )));
$$;

-- Beku berdasarkan tenggat snapshot pesanan (fee_due_at).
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
      and o.fee_due_at is not null
      and o.fee_due_at < now()
  );
$$;

-- Verifikasi serah terima kini mengisi fee_due_at dari pengaturan.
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
$$;

grant execute on function
  public.kontrakan_transition(uuid, text, uuid, text)
  to authenticated;
