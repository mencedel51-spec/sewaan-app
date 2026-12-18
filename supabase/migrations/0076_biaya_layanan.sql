-- ============================================================================
-- 0076 — Biaya layanan pelanggan Rp1.000, gratis 3 pesanan pertama
-- (keputusan Riki 19 Des 2026 01:34-01:36 WIB: "Aku berikan gratis
-- biaya layanan untuk 3x pesanan" + "Bagaimana kalo 1000?" +
-- "Ok buatkan dan prioritaskan").
--
-- Aturan terkunci:
--   * Biaya layanan dibayar PELANGGAN Rp1.000 per pesanan, tampil
--     terpisah di checkout; upah mitra tetap utuh tanpa potongan
--     (partner_amount = harga layanan pada commission rate 0).
--   * 3 pesanan pertama pelanggan GRATIS biaya layanan. Dihitung
--     server dari pesanan bukan-uji berstatus aktif/selesai;
--     batal/ditolak tidak menghabiskan jatah. Pesanan uji is_test
--     tidak dikenai biaya dan tidak dihitung.
--   * Bagian SEWAAN tercatat sebagai commission_amount =
--     service_fee (+ komisi persen harga layanan bila rate > 0),
--     konsisten di guard INSERT, transition_booking (selesai), dan
--     reassign_booking (mitra pengganti, biaya mengikuti asal).
--   * Nominal bisa diubah admin lewat platform_settings
--     'service_fee_default' tanpa APK baru.
-- Idempoten: aman dijalankan ulang. Uji lokal berurutan 0001-0076
-- dulu sebelum ke cloud.
-- ============================================================================

insert into public.platform_settings (key, value, description)
values ('service_fee_default', '1000',
        'Biaya layanan pelanggan per pesanan (IDR), gratis 3 pesanan pertama')
on conflict (key) do update
  set value = excluded.value, description = excluded.description;

-- ----------------------------------------------------------------------------
-- 1. Guard harga INSERT bookings (0074) + jatah gratis + upah utuh.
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
  -- Biaya layanan pelanggan (keputusan Riki 19 Des 2026): Rp1.000
  -- per pesanan, GRATIS untuk 3 pesanan pertama pelanggan. Yang
  -- dihitung: pesanan bukan-uji berstatus aktif/selesai (pending,
  -- accepted, on_the_way, in_progress, completed, disputed);
  -- dibatalkan/ditolak tidak menghabiskan jatah gratis. Pesanan uji
  -- (is_test, migrasi 0075) tidak dikenai biaya dan tidak dihitung.
  -- Kunci per pelanggan agar dua checkout bersamaan tidak sama-sama
  -- lolos sebagai pesanan gratis ke-3.
  perform pg_advisory_xact_lock(
    hashtext('sewaan_biaya_layanan_' || new.customer_id::text));
  if coalesce(new.is_test, false) then
    v_fee := 0;
  elsif (
    select count(*) from public.bookings b
    where b.customer_id = new.customer_id
      and not coalesce(b.is_test, false)
      and b.status in ('pending', 'accepted', 'on_the_way',
                       'in_progress', 'completed', 'disputed')
  ) < 3 then
    v_fee := 0;
  end if;
  v_rate := public.get_commission_rate();
  -- Upah mitra utuh: bagian SEWAAN = biaya layanan pelanggan (+
  -- komisi persen dari harga layanan bila suatu saat rate > 0);
  -- partner_amount = total - commission_amount = harga layanan
  -- utuh pada rate 0.
  v_commission := v_fee + round(v_service_price * v_rate / 100)::int;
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
-- 2. transition_booking (0063) — hanya rumus komisi saat selesai yang
--    berubah; perilaku lain persis sama.
-- ----------------------------------------------------------------------------
create or replace function public.transition_booking(
  p_booking_id uuid,
  p_to_status public.booking_status,
  p_actor_id uuid,
  p_note text default null
) returns setof public.bookings
  language plpgsql security definer as $$
  declare
    b public.bookings;
    v_role public.user_role;
    v_partner_id uuid;
    v_rate numeric;
    v_commission int;
    v_is_owner_partner boolean := false;
    v_conflict_proven boolean;
    v_needs_review boolean := false;
  begin
    -- 0. Tandai proses internal agar guard trigger (0002) mengizinkan.
    perform set_config('sewaan.internal_update', 'true', true);

    -- 1. Kunci baris booking — cegah dua transisi bersamaan.
    select * into b from public.bookings where id = p_booking_id for update;
    if not found then
      raise exception 'SEWAAN: booking % tidak ditemukan', p_booking_id;
    end if;
    if b.deleted_at is not null then
      raise exception 'SEWAAN: booking sudah dihapus';
    end if;

    -- 2. Peran aktor.
    select role into v_role from public.users where id = p_actor_id;
    if v_role is null then
      raise exception 'SEWAAN: aktor % bukan pengguna terdaftar', p_actor_id;
    end if;
    -- 2b. A1: identitas authenticated HARUS dari auth.uid(), bukan hanya
    -- parameter p_actor_id (impersonasi). Service role (klaim JWT
    -- service_role, auth.uid() NULL) boleh melewati aktor apa pun —
    -- pemanggil server (Edge Function) yang identitasnya sudah diverifikasi
    -- dari JWT. Validasi gagal -> transaksi batal -> flag ikut hilang.
    if not public.is_service_role() and auth.uid() is distinct from p_actor_id then
      raise exception 'SEWAAN: p_actor_id harus sama dengan pengguna login';
    end if;
    select id into v_partner_id from public.partner_profiles where user_id = p_actor_id;
    v_is_owner_partner := (v_partner_id is not null and v_partner_id = b.partner_id);

    -- 3. Validasi transisi + kepemilikan (tabel §5.2 Phase 1).
    if b.status = 'pending' and p_to_status = 'accepted' then
      if not v_is_owner_partner then
        raise exception 'SEWAAN: hanya mitra pemilik order yang boleh menerima';
      end if;
      -- 0023 (Phase 17, DIPERTAHANKAN di 0026): pesanan non-tunai
      -- hanya boleh diterima setelah pelanggan mengklaim sudah bayar
      -- (transfer_claimed_at terisi). Tunai tidak dicek: bayar di
      -- akhir. Bila tidak ada baris pembayaran non-tunai sama sekali
      -- (pesanan lama), lolos seperti sebelumnya — gate hanya menahan
      -- yang jelas-jelas belum dibayar.
      if exists (
        select 1 from public.payments
         where booking_id = b.id
           and method <> 'cash'
           and transfer_claimed_at is null
      ) then
        raise exception 'SEWAAN: pesanan % belum dibayar — mitra hanya boleh menerima setelah pelanggan mengklaim sudah bayar', b.booking_code;
      end if;
      -- 0027 (Phase 23): pembayaran yang DITOLAK admin juga
      -- memblokir Terima — bukan hanya klaim yang belum ada. Bila
      -- pesanan masih pending padahal payment-nya failed (mis. batal
      -- otomatis gagal), mitra tetap tidak bisa menerima.
      if exists (
        select 1 from public.payments
         where booking_id = b.id
           and method <> 'cash'
           and status = 'failed'
      ) then
        raise exception 'SEWAAN: pembayaran pesanan % ditolak admin — pesanan tidak bisa diterima', b.booking_code;
      end if;
    elsif b.status = 'pending' and p_to_status = 'rejected' then
      if not v_is_owner_partner then
        raise exception 'SEWAAN: hanya mitra pemilik order yang boleh menolak';
      end if;
      if p_note is null or btrim(p_note) = '' then
        raise exception 'SEWAAN: penolakan wajib disertai alasan';
      end if;
      -- 0063: alasan 'Jadwal bentrok' diverifikasi sistem.
      if p_note like 'Jadwal bentrok%' then
        v_conflict_proven := public.booking_conflict_proven(b);
        v_needs_review := not v_conflict_proven;
      end if;
    elsif b.status in ('pending', 'accepted', 'on_the_way')
          and p_to_status = 'cancelled' then
      -- 0063 (pembatalan beralasan): mitra pemilik boleh membatalkan
      -- pesanan yang sudah diterima (accepted/on_the_way) WAJIB alasan
      -- dari pilihan terkunci; saat pending mitra tetap memakai
      -- 'rejected'. Pelanggan/admin seperti sebelumnya.
      if v_is_owner_partner then
        if b.status = 'pending' then
          raise exception 'SEWAAN: mitra menolak pesanan pending, bukan membatalkan';
        end if;
        if p_note is null or btrim(p_note) = '' then
          raise exception 'SEWAAN: pembatalan oleh mitra wajib disertai alasan';
        end if;
        if p_note like 'Jadwal bentrok%' then
          v_conflict_proven := public.booking_conflict_proven(b);
          v_needs_review := not v_conflict_proven;
        else
          v_needs_review := true;
        end if;
      elsif v_role = 'customer' then
        if b.customer_id is distinct from p_actor_id then
          raise exception 'SEWAAN: hanya pelanggan pemilik order yang boleh membatalkan';
        end if;
        if b.status = 'on_the_way' then
          raise exception 'SEWAAN: pesanan yang mitra sudah berangkat tidak bisa dibatalkan pelanggan; hubungi admin lewat Pengaduan';
        end if;
        if p_note is null or btrim(p_note) = '' then
          raise exception 'SEWAAN: pembatalan wajib disertai alasan';
        end if;
      elsif v_role <> 'admin' then
        raise exception 'SEWAAN: peran % tidak boleh membatalkan', v_role;
      end if;
    elsif b.status = 'accepted' and p_to_status = 'on_the_way' then
      if not v_is_owner_partner then
        raise exception 'SEWAAN: hanya mitra pemilik order yang boleh berangkat';
      end if;
    elsif b.status = 'on_the_way' and p_to_status = 'in_progress' then
      if not v_is_owner_partner then
        raise exception 'SEWAAN: hanya mitra pemilik order yang boleh memulai pekerjaan';
      end if;
    elsif b.status = 'in_progress' and p_to_status = 'completed' then
      if not v_is_owner_partner then
        raise exception 'SEWAAN: hanya mitra pemilik order yang boleh menyelesaikan';
      end if;
      -- E-H1 (FASE 1, 6 Des 2026): completed mensyaratkan paid — HANYA
      --   bila setting require_paid_before_completed = 'true'.
      --   Setting false (default) -> lewati guard, perilaku lama.
      --   Setting true + tidak ada payment 'paid' -> tolak SEBELUM ada
      --   tulisan apa pun (transaksi batal total: status, history, dan
      --   komisi semuanya tidak terjadi).
      --   PERINGATAN TUNAI: dengan setting=true, booking tunai yang
      --   payment-nya masih 'unpaid' (selalu, hari ini) DITOLAK di sini.
      --   JANGAN aktifkan setting ini di produksi sebelum Riki memutuskan
      --   kebijakan konfirmasi tunai (draft non-aktif:
      --   supabase/functions/confirm-cash-payment/index.ts).
      -- 0063 (foto sebelum/sesudah + tanda tangan wajib): selesai
      -- hanya bila bukti serah terima lengkap — foto sebelum, foto
      -- sesudah, tanda tangan mitra, dan tanda tangan pelanggan ATAU
      -- alasan pelanggan tidak bersedia (ditandai tinjau admin).
      if not exists (
        select 1 from public.booking_completions c
         where c.booking_id = b.id
           and c.before_photo_path is not null
           and c.after_photo_path is not null
           and c.partner_signature_path is not null
           and (c.customer_signature_path is not null
                or (c.signature_refusal_reason is not null
                    and btrim(c.signature_refusal_reason) <> ''))
      ) then
        raise exception 'SEWAAN: foto sebelum, foto sesudah, dan tanda tangan serah terima wajib dilengkapi sebelum pesanan diselesaikan';
      end if;
      if public.require_paid_before_completed() then
        if not exists (select 1 from public.payments
                        where booking_id = b.id and status = 'paid') then
          raise exception 'COMPLETED_REQUIRES_PAID_PAYMENT: booking % belum memiliki pembayaran berstatus paid; selesaikan pembayaran dulu atau nonaktifkan setting require_paid_before_completed', b.id;
        end if;
      end if;
    elsif b.status = 'completed' and p_to_status = 'disputed' then
      if not (v_role = 'customer' and b.customer_id = p_actor_id) then
        raise exception 'SEWAAN: hanya pelanggan pemilik order yang boleh membuka sengketa';
      end if;
      if b.completed_at is null
         or now() > b.completed_at + interval '72 hours' then
        raise exception 'SEWAAN: batas sengketa 3x24 jam setelah selesai sudah lewat';
      end if;
      if exists (select 1 from public.complaints where booking_id = b.id) then
        raise exception 'SEWAAN: sudah ada pengaduan untuk booking ini';
      end if;
    elsif b.status = 'disputed' and p_to_status in ('completed', 'cancelled') then
      if v_role <> 'admin' then
        raise exception 'SEWAAN: hanya admin yang boleh memutuskan sengketa';
      end if;
    else
      raise exception 'SEWAAN: transisi ilegal % -> % oleh %', b.status, p_to_status, v_role;
    end if;

    -- 4. Tulis perubahan + history DALAM SATU transaksi.
    update public.bookings
       set status = p_to_status,
           completed_at = case when p_to_status = 'completed' and b.status <> 'disputed'
                               then now() else completed_at end,
           cancelled_by = case when p_to_status = 'cancelled' then p_actor_id else cancelled_by end,
           cancel_reason = case when p_to_status in ('cancelled', 'rejected') then p_note else cancel_reason end,
           cancel_conflict_proven = case when p_to_status in ('cancelled', 'rejected')
                                         then v_conflict_proven else cancel_conflict_proven end,
           cancel_needs_admin_review = case when p_to_status in ('cancelled', 'rejected')
                                            then v_needs_review else cancel_needs_admin_review end
     where id = b.id;

    insert into public.booking_status_history (booking_id, from_status, to_status, changed_by, note)
      values (b.id, b.status, p_to_status, p_actor_id, p_note);

    -- 5. Efek samping per transisi.
    if p_to_status = 'accepted' then
      perform public.notify_user(b.customer_id, b.id, 'Pesanan diterima',
        'Mitra sudah menerima pesanan ' || b.booking_code || '.', 'booking_update');
    elsif p_to_status = 'rejected' then
      perform public.notify_user(b.customer_id, b.id, 'Pesanan ditolak',
        'Mitra menolak pesanan ' || b.booking_code || ': ' || coalesce(p_note, '-'), 'booking_update');
      -- Pembayaran online yang belum lunas -> kedaluwarsa.
      update public.payments set status = 'expired' where booking_id = b.id
        and method <> 'cash' and status in ('unpaid', 'pending');
    elsif p_to_status = 'cancelled' then
      perform public.notify_user(b.customer_id, b.id, 'Pesanan dibatalkan',
        'Pesanan ' || b.booking_code || ' dibatalkan.', 'booking_update');
      perform public.notify_user(
        (select user_id from public.partner_profiles where id = b.partner_id),
        b.id, 'Pesanan dibatalkan',
        'Pesanan ' || b.booking_code || ' dibatalkan.', 'booking_update');
      if b.status = 'disputed' then
        -- Putusan admin: komisi yang sempat terbentuk dibatalkan.
        update public.commissions set payout_status = 'rejected' where booking_id = b.id;
      end if;
      -- Bila sudah bayar online: ajukan refund (dieksekusi Edge Function).
      if exists (select 1 from public.payments where booking_id = b.id
                  and method <> 'cash' and status = 'paid') then
        insert into public.payment_events (payment_id, event_type, gateway_status)
          select id, 'refund_requested', 'menunggu eksekusi gateway'
            from public.payments where booking_id = b.id
             and method <> 'cash' and status = 'paid';
      end if;
    elsif p_to_status = 'on_the_way' then
      perform public.notify_user(b.customer_id, b.id, 'Mitra sedang menuju lokasi',
        'Mitra sedang menuju alamat Anda untuk pesanan ' || b.booking_code || '.', 'booking_update');
    elsif p_to_status = 'in_progress' then
      perform public.notify_user(b.customer_id, b.id, 'Pekerjaan dimulai',
        'Mitra sudah mulai mengerjakan pesanan ' || b.booking_code || '.', 'booking_update');
    elsif p_to_status = 'completed' then
      if b.status <> 'disputed' then
        -- Selesai pertama kali: bentuk komisi (rate dari platform_settings).
        v_rate := public.get_commission_rate();
        -- 0076: bagian SEWAAN = biaya layanan pelanggan yang sudah
        -- tercatat di booking (+ komisi persen harga layanan bila
        -- rate > 0); upah mitra utuh pada rate 0.
        v_commission := coalesce(b.service_fee, 0)
          + round(b.service_price * v_rate / 100)::int;
        insert into public.commissions
          (booking_id, partner_id, rate_percent, commission_amount, partner_amount)
          values (b.id, b.partner_id, v_rate, v_commission, b.total_price - v_commission)
          on conflict (booking_id) do nothing;
        -- P1-KOMISI (5 Des 2026, lihat COMMISSION-AUTHORITY-2026-12-05.md):
        -- sinkronkan snapshot bookings dengan baris commissions yang
        -- otoritatif untuk payout. Bila rate berubah antara INSERT booking
        -- (snapshot rate lama) dan completed (rate saat completed), kedua
        -- nilai akan berbeda tanpa UPDATE ini. UPDATE membaca kembali
        -- baris commissions (bukan menghitung ulang) agar sumbernya satu.
        -- UPDATE ini lolos guard_bookings_update karena flag internal
        -- masih true; counter tidak ikut naik (status tidak berubah di
        -- UPDATE ini, dan old.status sudah 'completed').
        update public.bookings bk
           set commission_amount = c.commission_amount,
               partner_amount = c.partner_amount
          from public.commissions c
         where c.booking_id = bk.id and bk.id = b.id;
        perform public.notify_user(b.customer_id, b.id, 'Pekerjaan selesai',
          'Pesanan ' || b.booking_code || ' selesai. Silakan beri penilaian.', 'booking_update');
      else
        perform public.notify_user(b.customer_id, b.id, 'Sengketa diputuskan',
          'Sengketa pesanan ' || b.booking_code || ' diputuskan: pesanan tetap selesai.', 'booking_update');
      end if;
    elsif p_to_status = 'disputed' then
      perform public.notify_user(
        (select user_id from public.partner_profiles where id = b.partner_id),
        b.id, 'Ada pengaduan',
        'Pelanggan membuka sengketa untuk pesanan ' || b.booking_code || '.', 'complaint');
    end if;

    -- P1-F: reset flag internal di akhir jalur sukses, SETELAH semua
    -- tulisan selesai (UPDATE booking + history + efek samping di atas
    -- sudah dieksekusi beserta trigger bertingkatnya —
    -- guard_bookings_update, bookings_counter_trigger,
    -- guard_payments_proof_update — yang masih butuh flag=true selama
    -- UPDATE berlangsung). Tanpa reset, flag transaction-scoped tetap true
    -- sampai COMMIT dan UPDATE berikutnya dalam transaksi yang sama akan
    -- lolos guard (diuji S-F2). Jalur gagal (exception) membatalkan
    -- transaksi sehingga flag ikut hilang; reset di sini hanya untuk
    -- jalur sukses.
    perform set_config('sewaan.internal_update', 'false', true);

    return query select * from public.bookings where id = b.id;
  end;
  $$;
alter function public.transition_booking(uuid, public.booking_status, uuid, text) set search_path = '';
grant execute on function public.transition_booking(uuid, public.booking_status, uuid, text) to authenticated;

-- ----------------------------------------------------------------------------
-- 3. reassign_booking (0074) — biaya layanan mengikuti pesanan asal.
-- ----------------------------------------------------------------------------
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

  -- Harga layanan pengganti. Biaya layanan mengikuti pesanan asal
  -- (0076): pesanan gratis 3 pertama tetap gratis walau mitra
  -- diganti, pesanan berbayar tetap Rp1.000 — tidak dihitung ulang.
  v_service_price := v_unit_price * greatest(v_booking.quantity, 1);
  v_fee := coalesce(v_booking.service_fee, 0);
  v_rate := public.get_commission_rate();
  v_total := v_service_price + v_fee;
  v_commission := v_fee + round(v_service_price * v_rate / 100)::int;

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
revoke execute on function public.reassign_booking(uuid, text) from public;
grant execute on function public.reassign_booking(uuid, text) to authenticated, service_role;
