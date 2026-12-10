-- 0013_partner_accept_by_profile.sql
-- Perbaikan KRITIS bug Terima mitra (2026-12-09).
-- transition_booking di 0003, didefinisi ulang di 0008,
-- mensyaratkan users.role sama dengan partner untuk aksi mitra.
-- Pendaftaran mitra normal hanya membuat partner_profiles dan
-- TIDAK mengubah users.role, sehingga semua mitra (role customer)
-- tidak pernah bisa menerima, menolak, berangkat, memulai, atau
-- menyelesaikan order. Contoh: SWN-20261209-0001/0002 gagal
-- dengan pesan hanya mitra pemilik order yang boleh menerima.
--
-- Migrasi ini mendefinisikan ulang transition_booking dengan
-- isi yang sama persis, kecuali aksi mitra kini cukup dibuktikan
-- oleh kepemilikan partner_profiles (v_is_owner_partner), tanpa
-- mensyaratkan users.role sama dengan partner. Semua validasi
-- lain dipertahankan: status yang diizinkan, kepemilikan order,
-- alasan penolakan wajib, batas sengketa 3x24 jam, guard
-- pembayaran sebelum completed, notifikasi, komisi, dan riwayat.
-- Mitra tetap tidak boleh membatalkan: pemeriksaan itu kini
-- memakai v_is_owner_partner, bukan users.role.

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
    elsif b.status = 'pending' and p_to_status = 'rejected' then
      if not v_is_owner_partner then
        raise exception 'SEWAAN: hanya mitra pemilik order yang boleh menolak';
      end if;
      if p_note is null or btrim(p_note) = '' then
        raise exception 'SEWAAN: penolakan wajib disertai alasan';
      end if;
    elsif b.status in ('pending', 'accepted') and p_to_status = 'cancelled' then
      if v_is_owner_partner then
        raise exception 'SEWAAN: mitra tidak boleh membatalkan; hanya menolak saat pending';
      end if;
      if v_role = 'customer' and b.customer_id is distinct from p_actor_id then
        raise exception 'SEWAAN: hanya pelanggan pemilik order yang boleh membatalkan';
      end if;
      if v_role not in ('customer', 'admin') then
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
           cancel_reason = case when p_to_status = 'cancelled' then p_note else cancel_reason end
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
