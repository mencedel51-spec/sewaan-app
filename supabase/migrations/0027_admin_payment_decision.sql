-- 0027_admin_payment_decision.sql
-- Phase 23 (11 Des 2026): tombol admin di Pembayaran TIDAK BERFUNGSI.
--
-- Bukti (11 Des 02:10 WIB): Riki ketuk Tolak pada pembayaran Rp75.000
-- pesanan SWN-20261211-0002 (payment 3876a52c) -> toast "Pembayaran
-- ditolak", tapi payment tetap 'unpaid' dan updated_at tidak berubah.
-- Penyebab: AdminApi.update / confirmManualPayment melakukan UPDATE
-- langsung via PostgREST, padahal TIDAK ADA kebijakan RLS yang
-- mengizinkan klien mengubah status payments (hanya
-- payments_update_proof untuk bukti pelanggan sendiri) — dan aplikasi
-- tidak memeriksa apakah update mengubah baris (sukses palsu).
-- Edge Function confirm-manual-payment BELUM di-deploy (CLI mati) dan
-- RPC 0008-nya pun service_role-only + wajib bukti (QRIS tidak punya
-- bukti) — jadi jalur itu tidak bisa dipakai apa adanya.
--
-- Perbaikan (tanpa CLI, tanpa Edge Function):
--   (a) RPC baru public.admin_set_payment_status(p_payment_id,
--       p_to_status, p_note) — SECURITY DEFINER, hanya untuk
--       pengguna users.role='admin' (cek public.is_admin() dari
--       auth.uid()). 'paid' -> status paid + paid_at + confirmed_by
--       + jejak payment_events/admin_activity_logs + notifikasi
--       pelanggan & mitra. 'failed' -> status failed + jejak +
--       notifikasi + pesanan dibatalkan lewat transition_booking
--       (sebagai admin). Bila pesanan tidak bisa dibatalkan
--       (sudah bukan pending/accepted), pembayaran TETAP failed dan
--       hasilnya dilaporkan jujur di jsonb (booking_cancelled=false).
--       Tunai DITOLAK di RPC ini (kebijakan konfirmasi tunai Q-a..Q-d
--       belum diputuskan — jangan konfirmasi tunai dari modul ini).
--   (b) transition_booking dibangun ulang dari file 0026 (BUKAN dari
--       0003 — pelajaran Phase 22) + SATU tambahan: gate Terima juga
--       menolak bila ada payment non-tunai berstatus 'failed'.
--   (c) Aplikasi: AdminApi.update kini memeriksa baris benar-benar
--       berubah (sukses palsu tidak mungkin lagi); konfirmasi/tolak
--       admin memakai RPC ini dan memeriksa hasil jsonb-nya.
--
-- Diff 0027 vs 0026 (bagian transition_booking) sebelum commit:
-- bedanya HANYA gate failed-status di atas.
--

create or replace function public.admin_set_payment_status(
  p_payment_id uuid,
  p_to_status text,
  p_note text default null
) returns jsonb
  language plpgsql security definer
  set search_path = '' as $$
  declare
    v_admin_id uuid;
    v_pay public.payments%rowtype;
    v_updated public.payments%rowtype;
    v_booking public.bookings%rowtype;
    v_partner_user_id uuid;
    v_cancelled boolean := false;
    v_cancel_note text := null;
    v_note text;
  begin
    -- 0. Hanya admin (users.role='admin' untuk auth.uid()).
    v_admin_id := auth.uid();
    if v_admin_id is null or not public.is_admin() then
      raise exception 'SEWAAN: hanya admin yang boleh memutuskan pembayaran';
    end if;
    if p_to_status not in ('paid', 'failed') then
      raise exception 'SEWAAN: status pembayaran tidak valid: %', p_to_status;
    end if;
    v_note := coalesce(nullif(btrim(p_note), ''), 'Diputuskan oleh admin');

    -- Tandai proses internal agar guard trigger (0002/0006) mengizinkan.
    perform set_config('sewaan.internal_update', 'true', true);

    -- 1. Kunci baris payment.
    select * into v_pay from public.payments where id = p_payment_id for update;
    if not found then
      raise exception 'SEWAAN: pembayaran % tidak ditemukan', p_payment_id;
    end if;
    if v_pay.status not in ('unpaid', 'pending') then
      raise exception 'SEWAAN: pembayaran sudah diproses (%s)', v_pay.status;
    end if;
    -- Tunai tidak boleh diputuskan dari modul ini (Q-a..Q-d belum dijawab).
    if v_pay.method = 'cash' then
      raise exception 'SEWAAN: pembayaran tunai tidak bisa dikonfirmasi/ditolak dari sini';
    end if;

    -- 2. Muat pesanan + mitra pemilik (untuk notifikasi & pembatalan).
    select * into v_booking from public.bookings where id = v_pay.booking_id;
    if not found then
      raise exception 'SEWAAN: pesanan untuk pembayaran ini tidak ditemukan';
    end if;
    select user_id into v_partner_user_id
      from public.partner_profiles where id = v_booking.partner_id;

    -- 3. Ubah status (guard di WHERE: 0 baris = race, jangan lanjut).
    if p_to_status = 'paid' then
      update public.payments
         set status = 'paid',
             paid_at = now(),
             confirmed_by = v_admin_id
       where id = p_payment_id
         and status in ('unpaid', 'pending')
      returning * into v_updated;
      if not found then
        raise exception 'SEWAAN: pembayaran sudah diproses';
      end if;
      insert into public.payment_events
        (payment_id, event_type, gateway_status, raw_payload)
      values
        (p_payment_id, 'paid', 'admin_confirmed',
         jsonb_build_object('confirmed_by', v_admin_id, 'note', v_note,
                            'method', v_pay.method));
      insert into public.admin_activity_logs
        (admin_id, action, target_type, target_id, detail)
      values
        (v_admin_id, 'confirm_payment', 'payment', p_payment_id,
         jsonb_build_object('amount', v_pay.amount, 'note', v_note,
                            'booking_code', v_booking.booking_code));
      perform public.notify_user(v_booking.customer_id, v_pay.booking_id,
        'Pembayaran diterima',
        'Pembayaran untuk pesanan ' || v_booking.booking_code || ' sudah dikonfirmasi admin.',
        'payment');
      if v_partner_user_id is not null then
        perform public.notify_user(v_partner_user_id, v_pay.booking_id,
          'Pembayaran lunas',
          'Pembayaran pesanan ' || v_booking.booking_code || ' sudah dikonfirmasi admin. Pesanan bisa diterima.',
          'payment');
      end if;
    else -- 'failed'
      update public.payments
         set status = 'failed',
             confirmed_by = v_admin_id
       where id = p_payment_id
         and status in ('unpaid', 'pending')
      returning * into v_updated;
      if not found then
        raise exception 'SEWAAN: pembayaran sudah diproses';
      end if;
      insert into public.payment_events
        (payment_id, event_type, gateway_status, raw_payload)
      values
        (p_payment_id, 'failed', 'admin_rejected',
         jsonb_build_object('confirmed_by', v_admin_id, 'note', v_note,
                            'method', v_pay.method));
      insert into public.admin_activity_logs
        (admin_id, action, target_type, target_id, detail)
      values
        (v_admin_id, 'reject_payment', 'payment', p_payment_id,
         jsonb_build_object('amount', v_pay.amount, 'note', v_note,
                            'booking_code', v_booking.booking_code));
      -- Pesanan harus berhenti: batalkan lewat state machine (sebagai
      -- admin). Bila tidak bisa dibatalkan, pembayaran TETAP failed dan
      -- hasilnya dilaporkan — jangan batalkan seluruh transaksi.
      if v_booking.status in ('pending', 'accepted') then
        begin
          perform public.transition_booking(
            v_pay.booking_id, 'cancelled', v_admin_id,
            'Pembayaran ditolak admin: ' || v_note);
          v_cancelled := true;
        exception when others then
          v_cancel_note := SQLERRM;
        end;
      else
        v_cancel_note := 'Pesanan sudah ' || v_booking.status || ' — tidak bisa dibatalkan otomatis';
      end if;
      -- Beri tahu kedua pihak soal penolakan bayar (bila pesanan
      -- berhasil dibatalkan, transition_booking sudah memberi tahu
      -- soal pembatalan; notifikasi ini soal penolakan bayarnya).
      perform public.notify_user(v_booking.customer_id, v_pay.booking_id,
        'Pembayaran ditolak',
        'Pembayaran untuk pesanan ' || v_booking.booking_code || ' ditolak admin: ' || v_note,
        'payment');
      if v_partner_user_id is not null then
        perform public.notify_user(v_partner_user_id, v_pay.booking_id,
          'Pembayaran ditolak',
          'Pembayaran pesanan ' || v_booking.booking_code || ' ditolak admin: ' || v_note,
          'payment');
      end if;
    end if;

    -- Reset flag internal di akhir jalur sukses (pola P1-F, 0013).
    perform set_config('sewaan.internal_update', 'false', true);

    return jsonb_build_object(
      'ok', true,
      'payment', to_jsonb(v_updated),
      'booking_cancelled', v_cancelled,
      'booking_note', v_cancel_note
    );
  end;
  $$;

-- Hanya authenticated yang boleh memanggil; fungsi sendiri yang
-- memeriksa role admin (is_admin). anon tidak boleh.
revoke execute on function public.admin_set_payment_status(uuid, text, text) from public;
grant execute on function public.admin_set_payment_status(uuid, text, text) to authenticated;

-- ============================================================================
-- transition_booking: sama seperti file 0026, DITAMBAH gate failed-status
-- (Phase 23) di cabang pending -> accepted. Jangan bangun dari 0003.
-- ============================================================================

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
