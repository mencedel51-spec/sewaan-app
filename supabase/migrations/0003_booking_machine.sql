-- ============================================================================
-- SEWAAN — Migrasi 0003: State machine pemesanan + fungsi pendukung
-- Sumber: SEWAAN-PHASE-01 §5 (state machine) dan §6.3 (komisi)
--   * generate_booking_code()      — SWN-YYYYMMDD-XXXX (urut harian)
--   * transition_booking()         — SATU-SATUNYA jalan perubahan status.
--     Mengunci baris (FOR UPDATE), menolak transisi ilegal dengan
--     exception, menulis booking + history dalam satu transaksi.
--   * Trigger rating mitra + counter total_jobs / total_bookings.
--   * auto_cancel_stale_pending()  — job: pending > 15 menit tanpa respons.
--
-- KOREKSI terhadap DDL Phase 1 (dicatat, bukan diam-diam):
--   C3. Phase 1 §6.3 menyebut komisi dihitung dari "tabel konfigurasi
--       admin", tetapi tabel itu TIDAK ADA di DDL §4.4. Ditambahkan di
--       sini: platform_settings (key-value). Nilai awal
--       commission_rate_percent = 0 (MENUNGGU keputusan Riki, K-6) —
--       komisi Rp0 sampai Riki menetapkan angkanya.
--   C4. bookings.booking_code NOT NULL tanpa default — INSERT tanpa kode
--       akan gagal. Ditambahkan trigger BEFORE INSERT yang mengisi
--       kode otomatis bila kosong.
-- ============================================================================

-- ---------- Tabel konfigurasi platform (C3) ----------
create table platform_settings (
  key text primary key,
  value text not null,
  description text,
  updated_at timestamptz not null default now()
);
alter table platform_settings enable row level security;
create policy platform_settings_select on platform_settings for select using (true);
create policy platform_settings_admin_all on platform_settings for all
  using (is_admin()) with check (is_admin());
create trigger platform_settings_updated_at before update on platform_settings
  for each row execute function set_updated_at();

insert into platform_settings (key, value, description) values
  ('commission_rate_percent', '0', 'Komisi platform per booking selesai (%), 0 = menunggu keputusan Riki (K-6)'),
  ('min_payout_amount', '25000', 'Minimal pencairan mitra (IDR)'),
  ('service_fee_default', '0', 'Biaya layanan default per booking (IDR)'),
  ('booking_response_timeout_minutes', '15', 'Batas mitra merespons order pending (menit)'),
  ('dispute_window_hours', '72', 'Batas pelanggan membuka sengketa setelah selesai (jam)')
on conflict (key) do nothing;

create or replace function get_commission_rate() returns numeric
  language sql stable as $$
    select coalesce(nullif((select value from platform_settings
      where key = 'commission_rate_percent'), '')::numeric, 0);
  $$;

-- ---------- Kode booking ----------
create or replace function generate_booking_code() returns text
  language plpgsql as $$
  declare
    today text := to_char(now() at time zone 'Asia/Jakarta', 'YYYYMMDD');
    seq int;
  begin
    -- Kunci advisory per hari agar dua transaksi bersamaan tidak
    -- menghasilkan nomor urut yang sama.
    perform pg_advisory_xact_lock(hashtext('sewaan-booking-' || today));
    select count(*) + 1 into seq
      from bookings
     where booking_code like 'SWN-' || today || '-%';
    return 'SWN-' || today || '-' || lpad(seq::text, 4, '0');
  end;
  $$;

create or replace function assign_booking_code() returns trigger
  language plpgsql as $$
  begin
    if new.booking_code is null or new.booking_code = '' then
      new.booking_code := generate_booking_code();
    end if;
    return new;
  end;
  $$;
create trigger bookings_code_assign before insert on bookings
  for each row execute function assign_booking_code();

-- ---------- Notifikasi internal (in-app; push FCM BELUM AKTIF) ----------
create or replace function notify_user(
  p_user_id uuid, p_booking_id uuid, p_title text, p_body text, p_type text
) returns void
  language sql as $$
    insert into notifications (user_id, booking_id, title, body, type)
    values (p_user_id, p_booking_id, p_title, p_body, p_type);
  $$;

-- ---------- Rating mitra ----------
create or replace function refresh_partner_rating(p_partner_id uuid) returns void
  language plpgsql security definer as $$
  begin
    perform set_config('sewaan.internal_update', 'true', true);
    update partner_profiles pp
       set rating_avg = coalesce((
             select round(avg(rating)::numeric, 2) from reviews
              where partner_id = p_partner_id and deleted_at is null), 0),
           rating_count = (
             select count(*) from reviews
              where partner_id = p_partner_id and deleted_at is null)
     where pp.id = p_partner_id;
  end;
  $$;
create or replace function reviews_rating_trigger() returns trigger
  language plpgsql as $$
  begin
    if tg_op = 'DELETE' then
      perform refresh_partner_rating(old.partner_id);
      return old;
    else
      perform refresh_partner_rating(new.partner_id);
      return new;
    end if;
  end;
  $$;
create trigger reviews_refresh_rating
  after insert or update or delete on reviews
  for each row execute function reviews_rating_trigger();

-- ---------- Counter pekerjaan ----------
create or replace function bookings_counter_trigger() returns trigger
  language plpgsql as $$
  begin
    -- Masuk completed pertama kali (bukan dari disputed) -> +1.
    if new.status = 'completed'
       and old.status not in ('completed', 'disputed') then
      perform set_config('sewaan.internal_update', 'true', true);
      update partner_profiles set total_jobs = total_jobs + 1 where id = new.partner_id;
      update customer_profiles set total_bookings = total_bookings + 1
        where user_id = new.customer_id;
    -- completed -> disputed -> cancelled (putusan admin) -> -1 kembali.
    elsif new.status = 'cancelled' and old.status = 'disputed' then
      perform set_config('sewaan.internal_update', 'true', true);
      update partner_profiles set total_jobs = greatest(total_jobs - 1, 0)
        where id = new.partner_id;
      update customer_profiles set total_bookings = greatest(total_bookings - 1, 0)
        where user_id = new.customer_id;
    end if;
    return new;
  end;
  $$;
create trigger bookings_counter
  after update of status on bookings
  for each row execute function bookings_counter_trigger();

-- ============================================================================
-- transition_booking() — SATU-SATUNYA jalan perubahan status booking.
-- Tabel transisi (Phase 1 §5.2):
--   pending   -> accepted   (mitra pemilik order)
--   pending   -> rejected   (mitra, wajib alasan di p_note)
--   pending   -> cancelled  (pelanggan)
--   accepted  -> cancelled  (pelanggan)
--   accepted  -> on_the_way (mitra)
--   on_the_way-> in_progress(mitra)
--   in_progress->completed  (mitra; buat baris commissions)
--   completed -> disputed   (pelanggan, maks 72 jam setelah selesai,
--                            satu pengaduan per booking)
--   disputed  -> completed  (admin)
--   disputed  -> cancelled  (admin; komisi dibatalkan, refund diajukan)
-- Semua yang lain = ILEGAL -> exception, tidak ada yang berubah.
-- ============================================================================
create or replace function transition_booking(
  p_booking_id uuid,
  p_to_status booking_status,
  p_actor_id uuid,
  p_note text default null
) returns setof bookings
  language plpgsql security definer as $$
  declare
    b bookings;
    v_role user_role;
    v_partner_id uuid;
    v_rate numeric;
    v_commission int;
    v_is_owner_partner boolean := false;
  begin
    -- 0. Tandai proses internal agar guard trigger (0002) mengizinkan.
    perform set_config('sewaan.internal_update', 'true', true);

    -- 1. Kunci baris booking — cegah dua transisi bersamaan.
    select * into b from bookings where id = p_booking_id for update;
    if not found then
      raise exception 'SEWAAN: booking % tidak ditemukan', p_booking_id;
    end if;
    if b.deleted_at is not null then
      raise exception 'SEWAAN: booking sudah dihapus';
    end if;

    -- 2. Peran aktor.
    select role into v_role from users where id = p_actor_id;
    if v_role is null then
      raise exception 'SEWAAN: aktor % bukan pengguna terdaftar', p_actor_id;
    end if;
    select id into v_partner_id from partner_profiles where user_id = p_actor_id;
    v_is_owner_partner := (v_partner_id is not null and v_partner_id = b.partner_id);

    -- 3. Validasi transisi + kepemilikan (tabel §5.2).
    if b.status = 'pending' and p_to_status = 'accepted' then
      if not (v_role = 'partner' and v_is_owner_partner) then
        raise exception 'SEWAAN: hanya mitra pemilik order yang boleh menerima';
      end if;
    elsif b.status = 'pending' and p_to_status = 'rejected' then
      if not (v_role = 'partner' and v_is_owner_partner) then
        raise exception 'SEWAAN: hanya mitra pemilik order yang boleh menolak';
      end if;
      if p_note is null or btrim(p_note) = '' then
        raise exception 'SEWAAN: penolakan wajib disertai alasan';
      end if;
    elsif b.status in ('pending', 'accepted') and p_to_status = 'cancelled' then
      if v_role = 'partner' then
        raise exception 'SEWAAN: mitra tidak boleh membatalkan; hanya menolak saat pending';
      end if;
      if v_role = 'customer' and b.customer_id <> p_actor_id then
        raise exception 'SEWAAN: hanya pelanggan pemilik order yang boleh membatalkan';
      end if;
      if v_role not in ('customer', 'admin') then
        raise exception 'SEWAAN: peran % tidak boleh membatalkan', v_role;
      end if;
    elsif b.status = 'accepted' and p_to_status = 'on_the_way' then
      if not (v_role = 'partner' and v_is_owner_partner) then
        raise exception 'SEWAAN: hanya mitra pemilik order yang boleh berangkat';
      end if;
    elsif b.status = 'on_the_way' and p_to_status = 'in_progress' then
      if not (v_role = 'partner' and v_is_owner_partner) then
        raise exception 'SEWAAN: hanya mitra pemilik order yang boleh memulai pekerjaan';
      end if;
    elsif b.status = 'in_progress' and p_to_status = 'completed' then
      if not (v_role = 'partner' and v_is_owner_partner) then
        raise exception 'SEWAAN: hanya mitra pemilik order yang boleh menyelesaikan';
      end if;
    elsif b.status = 'completed' and p_to_status = 'disputed' then
      if not (v_role = 'customer' and b.customer_id = p_actor_id) then
        raise exception 'SEWAAN: hanya pelanggan pemilik order yang boleh membuka sengketa';
      end if;
      if b.completed_at is null
         or now() > b.completed_at + interval '72 hours' then
        raise exception 'SEWAAN: batas sengketa 3x24 jam setelah selesai sudah lewat';
      end if;
      if exists (select 1 from complaints where booking_id = b.id) then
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
    update bookings
       set status = p_to_status,
           completed_at = case when p_to_status = 'completed' and b.status <> 'disputed'
                               then now() else completed_at end,
           cancelled_by = case when p_to_status = 'cancelled' then p_actor_id else cancelled_by end,
           cancel_reason = case when p_to_status = 'cancelled' then p_note else cancel_reason end
     where id = b.id;

    insert into booking_status_history (booking_id, from_status, to_status, changed_by, note)
      values (b.id, b.status, p_to_status, p_actor_id, p_note);

    -- 5. Efek samping per transisi.
    if p_to_status = 'accepted' then
      perform notify_user(b.customer_id, b.id, 'Pesanan diterima',
        'Mitra sudah menerima pesanan ' || b.booking_code || '.', 'booking_update');
    elsif p_to_status = 'rejected' then
      perform notify_user(b.customer_id, b.id, 'Pesanan ditolak',
        'Mitra menolak pesanan ' || b.booking_code || ': ' || coalesce(p_note, '-'), 'booking_update');
      -- Pembayaran online yang belum lunas -> kedaluwarsa.
      update payments set status = 'expired' where booking_id = b.id
        and method <> 'cash' and status in ('unpaid', 'pending');
    elsif p_to_status = 'cancelled' then
      perform notify_user(b.customer_id, b.id, 'Pesanan dibatalkan',
        'Pesanan ' || b.booking_code || ' dibatalkan.', 'booking_update');
      perform notify_user(
        (select user_id from partner_profiles where id = b.partner_id),
        b.id, 'Pesanan dibatalkan',
        'Pesanan ' || b.booking_code || ' dibatalkan.', 'booking_update');
      if b.status = 'disputed' then
        -- Putusan admin: komisi yang sempat terbentuk dibatalkan.
        update commissions set payout_status = 'rejected' where booking_id = b.id;
      end if;
      -- Bila sudah bayar online: ajukan refund (dieksekusi Edge Function).
      if exists (select 1 from payments where booking_id = b.id
                  and method <> 'cash' and status = 'paid') then
        insert into payment_events (payment_id, event_type, gateway_status)
          select id, 'refund_requested', 'menunggu eksekusi gateway'
            from payments where booking_id = b.id
             and method <> 'cash' and status = 'paid';
      end if;
    elsif p_to_status = 'on_the_way' then
      perform notify_user(b.customer_id, b.id, 'Mitra sedang menuju lokasi',
        'Mitra sedang menuju alamat Anda untuk pesanan ' || b.booking_code || '.', 'booking_update');
    elsif p_to_status = 'in_progress' then
      perform notify_user(b.customer_id, b.id, 'Pekerjaan dimulai',
        'Mitra sudah mulai mengerjakan pesanan ' || b.booking_code || '.', 'booking_update');
    elsif p_to_status = 'completed' then
      if b.status <> 'disputed' then
        -- Selesai pertama kali: bentuk komisi (rate dari platform_settings).
        v_rate := get_commission_rate();
        v_commission := round(b.total_price * v_rate / 100)::int;
        insert into commissions
          (booking_id, partner_id, rate_percent, commission_amount, partner_amount)
          values (b.id, b.partner_id, v_rate, v_commission, b.total_price - v_commission)
          on conflict (booking_id) do nothing;
        perform notify_user(b.customer_id, b.id, 'Pekerjaan selesai',
          'Pesanan ' || b.booking_code || ' selesai. Silakan beri penilaian.', 'booking_update');
      else
        perform notify_user(b.customer_id, b.id, 'Sengketa diputuskan',
          'Sengketa pesanan ' || b.booking_code || ' diputuskan: pesanan tetap selesai.', 'booking_update');
      end if;
    elsif p_to_status = 'disputed' then
      perform notify_user(
        (select user_id from partner_profiles where id = b.partner_id),
        b.id, 'Ada pengaduan',
        'Pelanggan membuka sengketa untuk pesanan ' || b.booking_code || '.', 'complaint');
    end if;

    return query select * from bookings where id = b.id;
  end;
  $$;

grant execute on function transition_booking(uuid, booking_status, uuid, text) to authenticated;
grant execute on function generate_booking_code() to authenticated;

-- ---------- Job: batalkan pending yang tidak direspons mitra ----------
-- Dijalankan berkala (Supabase pg_cron / Edge Function terjadwal — Phase 8).
-- Di Supabase aktifkan lewat Dashboard > Database > Extensions (pg_cron),
-- lalu: select cron.schedule('sewaan-auto-cancel', '*/5 * * * *',
--   $$select auto_cancel_stale_pending()$$);
-- Di pengujian lokal, panggil fungsinya langsung.
create or replace function auto_cancel_stale_pending() returns int
  language plpgsql security definer as $$
  declare
    r record;
    n int := 0;
    v_timeout int;
  begin
    perform set_config('sewaan.internal_update', 'true', true);
    select coalesce(nullif((select value from platform_settings
      where key = 'booking_response_timeout_minutes'), '')::int, 15)
      into v_timeout;
    for r in select id, customer_id, partner_id, booking_code
               from bookings
              where status = 'pending'
                and created_at < now() - make_interval(mins => v_timeout)
              order by created_at
              for update
    loop
      update bookings set status = 'cancelled',
        cancel_reason = 'otomatis: mitra tidak merespons dalam ' || v_timeout || ' menit'
        where id = r.id;
      insert into booking_status_history (booking_id, from_status, to_status, changed_by, note)
        values (r.id, 'pending', 'cancelled', null,
                'otomatis: mitra tidak merespons dalam ' || v_timeout || ' menit');
      update payments set status = 'expired' where booking_id = r.id
        and method <> 'cash' and status in ('unpaid', 'pending');
      perform notify_user(r.customer_id, r.id, 'Pesanan dibatalkan otomatis',
        'Mitra tidak merespons pesanan ' || r.booking_code || ' dalam ' || v_timeout || ' menit.', 'booking_update');
      n := n + 1;
    end loop;
    return n;
  end;
  $$;
