-- SEWAAN — Migrasi 0063: lima tugas ronde berikutnya (15 Des 2026).
-- 1. Galeri Hasil Kerja Mitra (gallery_urls 0062 + bucket partner_gallery)
-- 2. Pembatalan beralasan + aturan bentrok (mitra boleh batalkan
--    accepted/on_the_way wajib alasan; bentrok diverifikasi sistem)
-- 3. Foto sebelum/sesudah + tanda tangan digital (booking_completions
--    + bucket privat booking_photos + gerbang completed)
-- 4. Struk digital (tanpa skema baru — data sudah ada)
-- 5. Jam kerja mitra (work_hours 0062, format JSON per hari)
-- View publik menambah work_hours + gallery_urls di AKHIR (pola 0045).

-- ---------------------------------------------------------------------------
-- 5+1. View publik: jam kerja + galeri terlihat pelanggan.
-- ---------------------------------------------------------------------------
create or replace view public.partner_profiles_public
  with (security_barrier = true) as
select
  id, display_name, bio, verification_status, is_online,
  rating_avg, rating_count, total_jobs,
  round(base_lat, 2) as lat_public,
  round(base_lng, 2) as lng_public,
  created_at,
  max_service_radius_km,
  accepted_customer_gender,
  (select u.avatar_url from public.users u
   where u.id = partner_profiles.user_id) as avatar_url,
  work_hours,
  gallery_urls
from public.partner_profiles
where verification_status = 'verified';

grant select on public.partner_profiles_public
  to anon, authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Jejak verifikasi bentrok pada pesanan.
-- ---------------------------------------------------------------------------
alter table public.bookings
  add column if not exists cancel_conflict_proven boolean,
  add column if not exists cancel_needs_admin_review boolean
    not null default false;

-- Bentrok TERBUKTI bila (a) ada pesanan lain mitra yang sama berstatus
-- aktif dengan jadwal beririsan (jendela 2 jam, karena tidak ada kolom
-- durasi), atau (b) jadwal pesanan di luar jam kerja mitra
-- (work_hours JSON {"mon":[8,17],...,"sun":null}, jam Asia/Jakarta).
create or replace function public.booking_conflict_proven(
  b public.bookings
) returns boolean
  language plpgsql stable security definer as $$
  declare
    v_hours text;
    v_json jsonb;
    v_day text;
    v_slot jsonb;
    v_local timestamp;
  begin
    if exists (
      select 1 from public.bookings o
       where o.partner_id = b.partner_id
         and o.id <> b.id
         and o.deleted_at is null
         and o.status in ('accepted', 'on_the_way', 'in_progress')
         and abs(extract(epoch from (o.scheduled_at - b.scheduled_at)))
             < 2 * 3600
    ) then
      return true;
    end if;
    select work_hours into v_hours
      from public.partner_profiles where id = b.partner_id;
    if v_hours is null or btrim(v_hours) = '' then
      return false;
    end if;
    begin
      v_json := v_hours::jsonb;
    exception when others then
      return false;
    end;
    v_local := b.scheduled_at at time zone 'Asia/Jakarta';
    v_day := (array['mon','tue','wed','thu','fri','sat','sun'])
             [extract(isodow from v_local)::int];
    v_slot := v_json -> v_day;
    if v_slot is null or v_slot = 'null'::jsonb then
      return true; -- hari libur mitra
    end if;
    return extract(hour from v_local) < (v_slot ->> 0)::int
        or extract(hour from v_local) >= (v_slot ->> 1)::int;
  end;
  $$;
alter function public.booking_conflict_proven(public.bookings)
  set search_path = '';
revoke execute on function public.booking_conflict_proven(public.bookings)
  from public;

-- ---------------------------------------------------------------------------
-- 3. Bukti penyelesaian: foto sebelum/sesudah + tanda tangan.
-- ---------------------------------------------------------------------------
create table if not exists public.booking_completions (
  booking_id uuid primary key
    references public.bookings(id) on delete cascade,
  before_photo_path text,
  after_photo_path text,
  customer_signature_path text,
  partner_signature_path text,
  signature_refusal_reason text,
  needs_admin_review boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.booking_completions enable row level security;
drop policy if exists "booking_completions_select_parties"
  on public.booking_completions;
create policy "booking_completions_select_parties"
  on public.booking_completions for select
  using (
    public.is_admin()
    or exists (
      select 1 from public.bookings bk
       where bk.id = booking_id
         and (bk.customer_id = auth.uid()
              or exists (select 1 from public.partner_profiles pp
                          where pp.id = bk.partner_id
                            and pp.user_id = auth.uid()))
    )
  );
-- Tanpa policy insert/update: hanya RPC di bawah yang menulis.

create or replace function public.attach_booking_completion(
  p_booking_id uuid,
  p_before_photo_path text default null,
  p_after_photo_path text default null,
  p_customer_signature_path text default null,
  p_partner_signature_path text default null,
  p_signature_refusal_reason text default null
) returns public.booking_completions
  language plpgsql security definer as $$
  declare
    b public.bookings;
    r public.booking_completions;
  begin
    select * into b from public.bookings where id = p_booking_id;
    if not found then
      raise exception 'SEWAAN: booking % tidak ditemukan', p_booking_id;
    end if;
    if not exists (select 1 from public.partner_profiles pp
                    where pp.id = b.partner_id
                      and pp.user_id = auth.uid()) then
      raise exception 'SEWAAN: hanya mitra pemilik pesanan yang boleh melampirkan bukti penyelesaian';
    end if;
    if b.status not in ('accepted', 'on_the_way', 'in_progress') then
      raise exception 'SEWAAN: bukti penyelesaian hanya untuk pesanan aktif';
    end if;
    insert into public.booking_completions as c (
      booking_id, before_photo_path, after_photo_path,
      customer_signature_path, partner_signature_path,
      signature_refusal_reason, needs_admin_review)
    values (
      p_booking_id, p_before_photo_path, p_after_photo_path,
      p_customer_signature_path, p_partner_signature_path,
      p_signature_refusal_reason,
      p_signature_refusal_reason is not null
        and btrim(p_signature_refusal_reason) <> '')
    on conflict (booking_id) do update set
      before_photo_path = coalesce(excluded.before_photo_path,
                                   c.before_photo_path),
      after_photo_path = coalesce(excluded.after_photo_path,
                                  c.after_photo_path),
      customer_signature_path = coalesce(excluded.customer_signature_path,
                                         c.customer_signature_path),
      partner_signature_path = coalesce(excluded.partner_signature_path,
                                        c.partner_signature_path),
      signature_refusal_reason = coalesce(excluded.signature_refusal_reason,
                                          c.signature_refusal_reason),
      needs_admin_review = c.needs_admin_review
        or (excluded.signature_refusal_reason is not null
            and btrim(excluded.signature_refusal_reason) <> ''),
      updated_at = now()
    returning * into r;
    return r;
  end;
  $$;
alter function public.attach_booking_completion(uuid, text, text, text, text, text)
  set search_path = '';
revoke execute on function public.attach_booking_completion(uuid, text, text, text, text, text)
  from public;
grant execute on function public.attach_booking_completion(uuid, text, text, text, text, text)
  to authenticated;

-- Bucket privat foto pesanan: folder = booking_id. Baca hanya pihak
-- pesanan + admin; tulis hanya mitra pemilik pesanan.
insert into storage.buckets (id, name, public)
values ('booking_photos', 'booking_photos', false)
on conflict (id) do nothing;

drop policy if exists "booking_photos_read_parties" on storage.objects;
create policy "booking_photos_read_parties" on storage.objects
  for select using (
    bucket_id = 'booking_photos'
    and (
      public.is_admin()
      or exists (
        select 1 from public.bookings bk
         where bk.id::text = (storage.foldername(name))[1]
           and (bk.customer_id = auth.uid()
                or exists (select 1 from public.partner_profiles pp
                            where pp.id = bk.partner_id
                              and pp.user_id = auth.uid()))
      )
    )
  );

drop policy if exists "booking_photos_write_partner" on storage.objects;
create policy "booking_photos_write_partner" on storage.objects
  for all
  using (
    bucket_id = 'booking_photos'
    and exists (
      select 1 from public.bookings bk
       join public.partner_profiles pp on pp.id = bk.partner_id
       where bk.id::text = (storage.foldername(name))[1]
         and pp.user_id = auth.uid()
    )
  )
  with check (
    bucket_id = 'booking_photos'
    and exists (
      select 1 from public.bookings bk
       join public.partner_profiles pp on pp.id = bk.partner_id
       where bk.id::text = (storage.foldername(name))[1]
         and pp.user_id = auth.uid()
    )
  );

-- ---------------------------------------------------------------------------
-- 1. Bucket galeri hasil kerja: baca publik (memang untuk dipamerkan),
-- tulis hanya folder pengguna sendiri (pola kontrakan_photos 0022).
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('partner_gallery', 'partner_gallery', true)
on conflict (id) do nothing;

drop policy if exists "partner_gallery_read_public" on storage.objects;
create policy "partner_gallery_read_public" on storage.objects
  for select using (bucket_id = 'partner_gallery');

drop policy if exists "partner_gallery_write_own_folder" on storage.objects;
create policy "partner_gallery_write_own_folder" on storage.objects
  for all
  using (
    bucket_id = 'partner_gallery'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'partner_gallery'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- ---------------------------------------------------------------------------
-- 2+3. transition_booking: basis 0027 (JANGAN bangun dari 0003),
-- ditambah pembatalan mitra beralasan + verifikasi bentrok + gerbang
-- bukti penyelesaian pada completed.
-- ---------------------------------------------------------------------------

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
        v_commission := round(b.total_price * v_rate / 100)::int;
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

alter function public.transition_booking(uuid, public.booking_status, uuid, text) set search_path = '';

grant execute on function public.transition_booking(uuid, public.booking_status, uuid, text) to authenticated;
