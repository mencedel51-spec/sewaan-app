-- 0026_restore_partner_owner_gate.sql
-- REGRESI KRITIS dari migrasi 0023 (Phase 17) — DIPERBAIKI di sini.
--
-- Migrasi 0023 membangun ulang transition_booking() dari versi 0003
-- ("sama persis seperti 0003 + gate"). Versi 0003 mensyaratkan
-- (v_role = 'partner' AND v_is_owner_partner) untuk semua aksi mitra.
-- Syarat role itu SUDAH dihapus migrasi 0013 (9 Des 2026): pendaftaran
-- mitra normal tidak mengubah users.role, jadi aksi mitra cukup
-- dibuktikan kepemilikan partner_profiles (v_is_owner_partner).
-- Akibat 0023 masuk cloud 11 Des 01:14 WIB: SEMUA mitra ber-role
-- customer (yaitu semua mitra normal) tidak bisa Terima/Tolak/
-- Berangkat/Mulai/Selesai order apa pun. Bukti: Tolak
-- SWN-20261211-0002 gagal 11 Des 02:00 WIB, "hanya mitra pemilik
-- order yang boleh menolak" (P0001), padahal kepemilikan benar.
--
-- Migrasi ini mengambil versi 0013 sebagai dasar (sudah benar) dan
-- MENAMBAHKAN gate 0023 ke cabang pending -> accepted, sehingga:
--   * aksi mitra: cukup v_is_owner_partner (aturan 0013 dipulihkan);
--   * gate QRIS/transfer Phase 17 DIPERTAHANKAN (Terima non-tunai
--     butuh klaim "Saya Sudah Bayar");
--   * perbaikan lain yang ikut hilang di 0023 ikut dipulihkan:
--     - A1: p_actor_id harus = auth.uid() (anti-impersonasi);
--     - E-H1: guard require_paid_before_completed() di completed;
--     - P1-KOMISI: sinkronisasi snapshot komisi di bookings;
--     - P1-F: reset flag sewaan.internal_update di akhir sukses;
--     - search_path = '' + nama public. (pengerasan 0008/0013).
--
-- Pelajaran proses: "sama seperti 0003" bukan bukti aman bila fungsi
-- live sudah berubah sejak 0003. Diff 0026 vs 0023 (file = versi live)
-- sebelum commit: bedanya HANYA butir-butir di atas.
--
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

grant execute on function public.transition_booking(uuid, public.booking_status, uuid, text) to authenticated;
