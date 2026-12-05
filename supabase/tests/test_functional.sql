-- ============================================================================
-- SEWAAN — Uji fungsional migrasi (dijalankan sebagai superuser postgres).
-- Skenario: buat data uji minimal, jalankan state machine sampai selesai,
-- lalu coba transisi ilegal + update langsung (keduanya HARUS gagal).
-- Setiap blok mengembalikan baris 'UJI ...: LOLOS/GAGAL' agar hasilnya
-- bisa dibaca dari output psql tanpa menebak.
-- ============================================================================

\echo '--- UJI 0: data uji ---'
insert into auth.users (id, email) values
  ('11111111-1111-1111-1111-111111111111', 'pelanggan@contoh.id'),
  ('22222222-2222-2222-2222-222222222222', 'mitra@contoh.id'),
  ('33333333-3333-3333-3333-333333333333', 'admin@contoh.id')
on conflict (id) do nothing;

insert into public.users (id, role, full_name, phone) values
  ('11111111-1111-1111-1111-111111111111', 'customer', 'Pelanggan Uji', '+6281234567890'),
  ('22222222-2222-2222-2222-222222222222', 'partner', 'Mitra Uji', '+6281234567891'),
  ('33333333-3333-3333-3333-333333333333', 'admin', 'Admin Uji', '+6281234567892')
on conflict (id) do nothing;

insert into public.customer_profiles (user_id) values
  ('11111111-1111-1111-1111-111111111111')
on conflict (user_id) do nothing;

insert into public.partner_profiles (user_id, display_name, verification_status, is_online, base_lat, base_lng)
values ('22222222-2222-2222-2222-222222222222', 'Mitra Uji Bersih', 'verified', true, -6.1541, 106.6291)
on conflict (user_id) do nothing;

insert into public.addresses (user_id, label, address_text, kota)
values ('11111111-1111-1111-1111-111111111111', 'Rumah', 'Jl. Contoh No. 1, Neglasari', 'Tangerang')
on conflict do nothing;

-- Layanan uji (pakai kategori dari seed).
insert into public.services (category_id, name, slug, base_price)
select id, 'Bersih Rumah Uji', 'bersih-rumah-uji', 100000
from public.categories where slug = 'cleaning-service'
on conflict (category_id, slug) do nothing;

insert into public.partner_services (partner_id, service_id, price)
select pp.id, s.id, 100000
from public.partner_profiles pp, public.services s
where pp.user_id = '22222222-2222-2222-2222-222222222222'
  and s.slug = 'bersih-rumah-uji'
on conflict (partner_id, service_id) do nothing;

\echo '--- UJI 1: buat booking (kode otomatis SWN-YYYYMMDD-XXXX) ---'
insert into public.bookings
  (customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
   service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
select '11111111-1111-1111-1111-111111111111', pp.id, ps.id,
  'Jl. Contoh No. 1, Neglasari, Tangerang', now() + interval '2 hours',
  100000, 0, 100000, 0, 100000, 'cash'
from public.partner_profiles pp
join public.partner_services ps on ps.partner_id = pp.id
where pp.user_id = '22222222-2222-2222-2222-222222222222'
limit 1
returning id, booking_code, status;

\echo '--- UJI 2: state machine legal sampai completed ---'
-- Simpan id booking uji ke tabel sementara.
create temp table if not exists _uji_booking (id uuid);
delete from _uji_booking;
insert into _uji_booking
  select id from public.bookings
  where customer_id = '11111111-1111-1111-1111-111111111111'
  order by created_at desc limit 1;

select 'UJI 2a pending->accepted (mitra): ' ||
  case when (select status from public.transition_booking(
    (select id from _uji_booking), 'accepted',
    '22222222-2222-2222-2222-222222222222', null)) = 'accepted'
  then 'LOLOS' else 'GAGAL' end;

select 'UJI 2b accepted->on_the_way (mitra): ' ||
  case when (select status from public.transition_booking(
    (select id from _uji_booking), 'on_the_way',
    '22222222-2222-2222-2222-222222222222', null)) = 'on_the_way'
  then 'LOLOS' else 'GAGAL' end;

select 'UJI 2c on_the_way->in_progress (mitra): ' ||
  case when (select status from public.transition_booking(
    (select id from _uji_booking), 'in_progress',
    '22222222-2222-2222-2222-222222222222', null)) = 'in_progress'
  then 'LOLOS' else 'GAGAL' end;

select 'UJI 2d in_progress->completed (mitra): ' ||
  case when (select status from public.transition_booking(
    (select id from _uji_booking), 'completed',
    '22222222-2222-2222-2222-222222222222', 'Pekerjaan selesai')) = 'completed'
  then 'LOLOS' else 'GAGAL' end;

select 'UJI 2e history = 4 baris: ' ||
  case when (select count(*) from public.booking_status_history
             where booking_id = (select id from _uji_booking)) = 4
  then 'LOLOS' else 'GAGAL' end;

select 'UJI 2f commissions terbentuk (rate 0): ' ||
  case when exists (select 1 from public.commissions
                    where booking_id = (select id from _uji_booking)
                      and rate_percent = 0 and commission_amount = 0)
  then 'LOLOS' else 'GAGAL' end;

select 'UJI 2g counter total_jobs=1 & total_bookings=1: ' ||
  case when (select total_jobs from public.partner_profiles
             where user_id = '22222222-2222-2222-2222-222222222222') = 1
        and (select total_bookings from public.customer_profiles
             where user_id = '11111111-1111-1111-1111-111111111111') = 1
  then 'LOLOS' else 'GAGAL' end;

select 'UJI 2h notifikasi in-app terkirim (>=3): ' ||
  case when (select count(*) from public.notifications
             where booking_id = (select id from _uji_booking)) >= 3
  then 'LOLOS' else 'GAGAL' end;

\echo '--- UJI 3: review -> rating mitra terhitung ulang ---'
insert into public.reviews (booking_id, customer_id, partner_id, rating, comment)
select id, '11111111-1111-1111-1111-111111111111',
  (select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222'),
  5, 'Bagus dan rapi.'
from _uji_booking;

select 'UJI 3 rating_avg=5.00 & rating_count=1: ' ||
  case when (select rating_avg from public.partner_profiles
             where user_id = '22222222-2222-2222-2222-222222222222') = 5.00
        and (select rating_count from public.partner_profiles
             where user_id = '22222222-2222-2222-2222-222222222222') = 1
  then 'LOLOS' else 'GAGAL' end;

\echo '--- UJI 4: transisi ILEGAL harus ditolak ---'
-- Booking kedua (masih pending).
insert into public.bookings
  (customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
   service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
select '11111111-1111-1111-1111-111111111111', pp.id, ps.id,
  'Jl. Contoh No. 1, Neglasari, Tangerang', now() + interval '3 hours',
  100000, 0, 100000, 0, 100000, 'cash'
from public.partner_profiles pp
join public.partner_services ps on ps.partner_id = pp.id
where pp.user_id = '22222222-2222-2222-2222-222222222222'
limit 1;
create temp table if not exists _uji_booking2 (id uuid);
delete from _uji_booking2;
insert into _uji_booking2
  select id from public.bookings
  where customer_id = '11111111-1111-1111-1111-111111111111' and status = 'pending'
  order by created_at desc limit 1;

do $$
declare
  v_id uuid := (select id from _uji_booking2);
begin
  -- Pelanggan mencoba pending -> completed langsung (ILEGAL).
  begin
    perform public.transition_booking(v_id, 'completed',
      '11111111-1111-1111-1111-111111111111', null);
    raise notice 'UJI 4a pending->completed oleh pelanggan: GAGAL (tidak ditolak!)';
  exception when others then
    raise notice 'UJI 4a pending->completed oleh pelanggan: LOLOS (ditolak: %)', sqlerrm;
  end;
  -- Pelanggan mencoba membatalkan booking orang lain? (booking ini miliknya;
  -- uji aktor salah: mitra mencoba cancel — ILEGAL karena mitra tak boleh cancel).
  begin
    perform public.transition_booking(v_id, 'cancelled',
      '22222222-2222-2222-2222-222222222222', null);
    raise notice 'UJI 4b mitra membatalkan: GAGAL (tidak ditolak!)';
  exception when others then
    raise notice 'UJI 4b mitra membatalkan: LOLOS (ditolak: %)', sqlerrm;
  end;
  -- Status booking kedua harus tetap pending.
  if (select status from public.bookings where id = v_id) = 'pending' then
    raise notice 'UJI 4c status tetap pending setelah 2x ilegal: LOLOS';
  else
    raise notice 'UJI 4c status tetap pending setelah 2x ilegal: GAGAL';
  end if;
end $$;

\echo '--- UJI 5: update status LANGSUNG harus ditolak guard trigger ---'
do $$
declare
  v_id uuid := (select id from _uji_booking2);
begin
  begin
    update public.bookings set status = 'completed' where id = v_id;
    raise notice 'UJI 5 update status langsung: GAGAL (tidak ditolak!)';
  exception when others then
    raise notice 'UJI 5 update status langsung: LOLOS (ditolak: %)', sqlerrm;
  end;
end $$;

\echo '--- UJI 6: idempotency payment (duplikat key ditolak) ---'
insert into public.payments (booking_id, method, status, amount, gateway, idempotency_key)
select id, 'cash', 'unpaid', 100000, null, 'uji-idempotency-001' from _uji_booking2;

do $$
begin
  begin
    insert into public.payments (booking_id, method, status, amount, gateway, idempotency_key)
    select id, 'cash', 'unpaid', 100000, null, 'uji-idempotency-001' from _uji_booking2;
    raise notice 'UJI 6 duplikat idempotency_key: GAGAL (tidak ditolak!)';
  exception when unique_violation then
    raise notice 'UJI 6 duplikat idempotency_key: LOLOS (unique violation)';
  end;
end $$;

\echo '--- UJI 7: transfer manual (buat + lampir bukti, status tak boleh diubah klien) ---'
insert into public.payments (booking_id, method, status, amount, gateway, idempotency_key)
select id, 'bank_transfer', 'unpaid', 100000, 'manual', 'uji-manual-001' from _uji_booking2;

select 'UJI 7a payment manual terbentuk: ' ||
  case when exists (select 1 from public.payments where idempotency_key = 'uji-manual-001'
                    and method = 'bank_transfer' and gateway = 'manual' and status = 'unpaid')
  then 'LOLOS' else 'GAGAL' end;

update public.payments set proof_storage_path = 'payment_proofs/uji/bukti.jpg'
  where idempotency_key = 'uji-manual-001';
select 'UJI 7b lampir bukti diizinkan: ' ||
  case when (select proof_storage_path from public.payments
             where idempotency_key = 'uji-manual-001') = 'payment_proofs/uji/bukti.jpg'
  then 'LOLOS' else 'GAGAL' end;

do $$
begin
  begin
    update public.payments set status = 'paid' where idempotency_key = 'uji-manual-001';
    raise notice 'UJI 7c klien ubah status jadi paid: GAGAL (tidak ditolak!)';
  exception when others then
    raise notice 'UJI 7c klien ubah status jadi paid: LOLOS (ditolak: %)', sqlerrm;
  end;
end $$;

\echo '--- UJI 8: auto-cancel pending yang kedaluwarsa ---'
update public.bookings set created_at = now() - interval '20 minutes'
  where id = (select id from _uji_booking2);
-- PENTING: panggil fungsi dulu DALAM SATU blok DO, baru periksa status.
-- (Versi sebelumnya memeriksa status dalam ekspresi yang sama dengan
-- pemanggilan fungsi — urutan evaluasi SQL tidak dijamin — dan sempat
-- salah melaporkan GAGAL padahal booking sudah terbatalkan.)
do $$
declare
  n int;
  v_status booking_status;
begin
  n := public.auto_cancel_stale_pending();
  select status into v_status from public.bookings where id = (select id from _uji_booking2);
  if n = 1 and v_status = 'cancelled' then
    raise notice 'UJI 8 auto_cancel_stale_pending membatalkan 1 booking: LOLOS';
  else
    raise notice 'UJI 8 auto_cancel_stale_pending membatalkan 1 booking: GAGAL (n=%, status=%)', n, v_status;
  end if;
end $$;

\echo '--- UJI 9: format kode booking ---'
select 'UJI 9 kode SWN-YYYYMMDD-XXXX: ' ||
  case when (select booking_code from public.bookings
             where id = (select id from _uji_booking)) ~ '^SWN-[0-9]{8}-[0-9]{4}$'
  then 'LOLOS' else 'GAGAL' end;
