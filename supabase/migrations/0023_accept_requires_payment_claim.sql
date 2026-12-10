-- ============================================================================
-- SEWAAN — Migrasi 0023: Gate Terima untuk pesanan non-tunai (Phase 17).
--
-- Temuan uji Riki 11 Des 00:49 WIB (terverifikasi di cloud):
-- pesanan SWN-20261211-0001, Urut/Pijit Rp75.000, QRIS, payment
-- status unpaid, booking status accepted — mitra bisa Terima bahkan
-- Berangkat sebelum uang masuk, padahal QRIS/transfer seharusnya
-- bayar di muka.
--
-- Penyebab: transition_booking() (migrasi 0003) mengizinkan
-- pending -> accepted oleh mitra pemilik TANPA cek pembayaran.
-- Tunai memang begitu (bayar di akhir). QRIS/transfer tidak.
--
-- Aturan baru (DIKUNCI Riki 11 Des 00:51 WIB):
-- mitra TIDAK bisa Terima pesanan non-tunai (qris/bank_transfer)
-- sebelum pelanggan mengklaim sudah bayar, yaitu
-- payments.transfer_claimed_at terisi (tombol "Saya Sudah Bayar").
-- Gate memakai KLAIM pelanggan, BUKAN konfirmasi admin — Edge
-- Function confirm-manual-payment BELUM di-deploy, jadi konfirmasi
-- admin tetap menunggu itu (di luar ronde ini).
--
-- Implementasi: CREATE OR REPLACE atas transition_booking() dengan
-- isi yang SAMA PERSIS seperti migrasi 0003, ditambah SATU blok gate
-- di cabang pending -> accepted. Migrasi 0003 TIDAK diubah.
-- Tunai tidak berubah. Tolak/batal tetap bisa (tolak justru
-- meng-kedaluwarsakan pembayaran online yang belum lunas, seperti
-- sebelumnya).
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
      -- 0023 (Phase 17): pesanan non-tunai hanya boleh diterima setelah
      -- pelanggan mengklaim sudah bayar (transfer_claimed_at terisi).
      -- Tunai tidak dicek: bayar di akhir. Bila tidak ada baris
      -- pembayaran non-tunai sama sekali (pesanan lama), lolos seperti
      -- sebelumnya — gate hanya menahan yang jelas-jelas belum dibayar.
      if exists (
        select 1 from payments
         where booking_id = b.id
           and method <> 'cash'
           and transfer_claimed_at is null
      ) then
        raise exception 'SEWAAN: pesanan % belum dibayar — mitra hanya boleh menerima setelah pelanggan mengklaim sudah bayar', b.booking_code;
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
