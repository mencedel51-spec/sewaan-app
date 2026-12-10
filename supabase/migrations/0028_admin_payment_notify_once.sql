-- 0028_admin_payment_notify_once.sql
-- Phase 28 (11 Des 2026): penolakan pembayaran admin menulis DUPLIKAT
-- notifikasi + alasan tidak pernah ditanyakan.
--
-- Bukti (11 Des 03:34 WIB, penolakan 0008): 4 baris masuk ke tabel
-- notifications — 2x "Pesanan dibatalkan" (identik) + 2x "Pembayaran
-- ditolak" (hampir identik), semuanya ke user yang sama karena Riki
-- merangkap pelanggan+mitra. Penyebab: cabang 'failed' di
-- admin_set_payment_status (0027) memanggil transition_booking (yang
-- menulis "Pesanan dibatalkan" ke pelanggan DAN mitra) LALU menulis
-- sendiri "Pembayaran ditolak" ke pelanggan DAN mitra — jadi satu
-- peristiwa = 2 baris per penerima.
--
-- Perbaikan (tanpa CLI, tanpa Edge Function):
--   (a) notify_user() kini diam bila flag transaksi-lokal
--       sewaan.skip_notify = 'true'. Flag HANYA dinyalakan oleh
--       admin_set_payment_status di sekitar pemanggilan
--       transition_booking-nya; pemanggil lain tidak pernah
--       menyalakannya, jadi perilaku mereka tidak berubah.
--   (b) admin_set_payment_status (salinan PERSIS dari 0027 kecuali
--       cabang 'failed'): nyalakan flag -> transition_booking ->
--       matikan flag (di jalur sukses MAUPUN exception) -> kirim
--       SATU notifikasi gabungan per penerima: "Pembayaran ditolak"
--       + alasan asli (p_note) + ". Pesanan dibatalkan." bila pesanan
--       berhasil dibatalkan. Satu peristiwa = satu baris per penerima.
--   (c) Cabang 'paid' TIDAK diubah (tidak ada duplikasi di sana:
--       tidak ada pemanggilan transition_booking, dan kedua
--       notifikasinya berbeda per penerima).
--   (d) Alasan penolakan (p_note) sudah mengalir ke jejak
--       (payment_events / admin_activity_logs /
--       booking_status_history.note) — dialog admin kini WAJIB
--       meminta alasan (perubahan aplikasi, bukan migrasi ini).
--   (e) transition_booking TIDAK disentuh di migrasi ini (salinan
--       0027 tetap berlaku) — flag ditegakkan di notify_user.
--
-- Diff 0028 vs 0027 (bagian admin_set_payment_status) sebelum commit:
-- bedanya HANYA flag skip_notify + satu notifikasi gabungan di atas.

create or replace function public.notify_user(
  p_user_id uuid, p_booking_id uuid, p_title text, p_body text, p_type text
) returns void
  language plpgsql as $$
  begin
    -- Phase 28: pemanggil yang sedang menekan notifikasi
    -- transition_booking (admin_set_payment_status) menyalakan flag
    -- ini supaya satu peristiwa hanya menghasilkan satu baris per
    -- penerima. Tanpa flag, perilaku normal (tulis baris).
    if current_setting('sewaan.skip_notify', true) = 'true' then
      return;
    end if;
    insert into public.notifications (user_id, booking_id, title, body, type)
    values (p_user_id, p_booking_id, p_title, p_body, p_type);
  end;
  $$;
alter function public.notify_user(uuid, uuid, text, text, text) set search_path = '';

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
      -- Phase 28: SATU notifikasi per penerima. transition_booking
      -- menulis "Pesanan dibatalkan" sendiri; bila dibiarkan, satu
      -- penolakan = 2 baris per penerima (batal + tolak). Karena itu
      -- nyalakan flag sewaan.skip_notify (transaksi-lokal) sebelum
      -- memanggil transition_booking supaya notify_user diam, lalu
      -- matikan lagi — dan RPC ini yang mengirim SATU notifikasi
      -- gabungan (tolak + alasan + batal) di bawah.
      if v_booking.status in ('pending', 'accepted') then
        begin
          perform set_config('sewaan.skip_notify', 'true', true);
          perform public.transition_booking(
            v_pay.booking_id, 'cancelled', v_admin_id,
            'Pembayaran ditolak admin: ' || v_note);
          perform set_config('sewaan.skip_notify', 'false', true);
          v_cancelled := true;
        exception when others then
          perform set_config('sewaan.skip_notify', 'false', true);
          v_cancel_note := SQLERRM;
        end;
      else
        v_cancel_note := 'Pesanan sudah ' || v_booking.status || ' — tidak bisa dibatalkan otomatis';
      end if;
      -- SATU notifikasi per penerima: penolakan + alasan asli +
      -- (bila berhasil) pembatalan pesanan. Tidak ada baris "Pesanan
      -- dibatalkan" terpisah — itu yang menimbulkan duplikat.
      perform public.notify_user(v_booking.customer_id, v_pay.booking_id,
        'Pembayaran ditolak',
        'Pembayaran untuk pesanan ' || v_booking.booking_code || ' ditolak admin: ' || v_note
          || case when v_cancelled then '. Pesanan dibatalkan.'
                  else '. ' || coalesce(v_cancel_note, 'Pesanan tidak berubah.') end,
        'payment');
      if v_partner_user_id is not null then
        perform public.notify_user(v_partner_user_id, v_pay.booking_id,
          'Pembayaran ditolak',
          'Pembayaran pesanan ' || v_booking.booking_code || ' ditolak admin: ' || v_note
          || case when v_cancelled then '. Pesanan dibatalkan.'
                  else '. ' || coalesce(v_cancel_note, 'Pesanan tidak berubah.') end,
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
