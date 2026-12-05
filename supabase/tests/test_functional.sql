-- ============================================================================
-- SEWAAN — Uji fungsional migrasi (dijalankan sebagai superuser postgres).
-- Skenario: buat data uji minimal, jalankan state machine sampai selesai,
-- lalu coba transisi ilegal + update langsung (keduanya HARUS gagal).
-- Setiap blok mengembalikan baris 'UJI ...: LOLOS/GAGAL' agar hasilnya
-- bisa dibaca dari output psql tanpa menebak.
-- (G, P2 — 5 Des 2026): SETIAP uji juga mencatat ke tabel
-- public._uji_functional_results (pola sama seperti _uji_security_results
-- di test_security_0008.sql). Gerbang di AKHIR file ini me-raise exception
-- bila ada satu pun GAGAL, sehingga psql (ON_ERROR_STOP=1) keluar nonzero
-- dan run_local_tests.sh (gerbang 6b) menggagalkan suite — regresi tidak
-- lagi bisa tercetak GAGAL sementara suite tetap EXIT=0.
-- ============================================================================

drop table if exists public._uji_functional_results;
create table public._uji_functional_results (
  test_id text primary key,
  hasil text not null check (hasil in ('LOLOS', 'GAGAL')),
  detail text
);
grant select, insert, update, delete on public._uji_functional_results
  to anon, authenticated, service_role;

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
-- A1 (0008): transition_booking kini memeriksa auth.uid() == p_actor_id.
-- Uji dijalankan sebagai postgres tanpa JWT, jadi simulasikan identitas
-- mitra lewat GUC stub (sewaan.test_uid + klaim JWT authenticated).
select set_config('sewaan.test_uid', '22222222-2222-2222-2222-222222222222', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
-- Simpan id booking uji ke tabel sementara.
create temp table if not exists _uji_booking (id uuid);
delete from _uji_booking;
insert into _uji_booking
  select id from public.bookings
  where customer_id = '11111111-1111-1111-1111-111111111111'
  order by created_at desc limit 1;

insert into public._uji_functional_results (test_id, hasil, detail)
select 'UJI 2a', case when (select status from public.transition_booking(
    (select id from _uji_booking), 'accepted',
    '22222222-2222-2222-2222-222222222222', null)) = 'accepted' then 'LOLOS' else 'GAGAL' end, 'UJI 2a pending->accepted (mitra)';
select test_id || ': ' || hasil as "UJI 2a" from public._uji_functional_results where test_id = 'UJI 2a';

insert into public._uji_functional_results (test_id, hasil, detail)
select 'UJI 2b', case when (select status from public.transition_booking(
    (select id from _uji_booking), 'on_the_way',
    '22222222-2222-2222-2222-222222222222', null)) = 'on_the_way' then 'LOLOS' else 'GAGAL' end, 'UJI 2b accepted->on_the_way (mitra)';
select test_id || ': ' || hasil as "UJI 2b" from public._uji_functional_results where test_id = 'UJI 2b';

insert into public._uji_functional_results (test_id, hasil, detail)
select 'UJI 2c', case when (select status from public.transition_booking(
    (select id from _uji_booking), 'in_progress',
    '22222222-2222-2222-2222-222222222222', null)) = 'in_progress' then 'LOLOS' else 'GAGAL' end, 'UJI 2c on_the_way->in_progress (mitra)';
select test_id || ': ' || hasil as "UJI 2c" from public._uji_functional_results where test_id = 'UJI 2c';

insert into public._uji_functional_results (test_id, hasil, detail)
select 'UJI 2d', case when (select status from public.transition_booking(
    (select id from _uji_booking), 'completed',
    '22222222-2222-2222-2222-222222222222', 'Pekerjaan selesai')) = 'completed' then 'LOLOS' else 'GAGAL' end, 'UJI 2d in_progress->completed (mitra)';
select test_id || ': ' || hasil as "UJI 2d" from public._uji_functional_results where test_id = 'UJI 2d';

insert into public._uji_functional_results (test_id, hasil, detail)
select 'UJI 2e', case when (select count(*) from public.booking_status_history
             where booking_id = (select id from _uji_booking)) = 4 then 'LOLOS' else 'GAGAL' end, 'UJI 2e history = 4 baris';
select test_id || ': ' || hasil as "UJI 2e" from public._uji_functional_results where test_id = 'UJI 2e';

insert into public._uji_functional_results (test_id, hasil, detail)
select 'UJI 2f', case when exists (select 1 from public.commissions
                    where booking_id = (select id from _uji_booking)
                      and rate_percent = 0 and commission_amount = 0) then 'LOLOS' else 'GAGAL' end, 'UJI 2f commissions terbentuk (rate 0)';
select test_id || ': ' || hasil as "UJI 2f" from public._uji_functional_results where test_id = 'UJI 2f';

insert into public._uji_functional_results (test_id, hasil, detail)
select 'UJI 2g', case when (select total_jobs from public.partner_profiles
             where user_id = '22222222-2222-2222-2222-222222222222') = 1
        and (select total_bookings from public.customer_profiles
             where user_id = '11111111-1111-1111-1111-111111111111') = 1 then 'LOLOS' else 'GAGAL' end, 'UJI 2g counter total_jobs=1 & total_bookings=1';
select test_id || ': ' || hasil as "UJI 2g" from public._uji_functional_results where test_id = 'UJI 2g';

insert into public._uji_functional_results (test_id, hasil, detail)
select 'UJI 2h', case when (select count(*) from public.notifications
             where booking_id = (select id from _uji_booking)) >= 3 then 'LOLOS' else 'GAGAL' end, 'UJI 2h notifikasi in-app terkirim (>=3)';
select test_id || ': ' || hasil as "UJI 2h" from public._uji_functional_results where test_id = 'UJI 2h';

\echo '--- UJI 3: review -> rating mitra terhitung ulang ---'
insert into public.reviews (booking_id, customer_id, partner_id, rating, comment)
select id, '11111111-1111-1111-1111-111111111111',
  (select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222'),
  5, 'Bagus dan rapi.'
from _uji_booking;

insert into public._uji_functional_results (test_id, hasil, detail)
select 'UJI 3', case when (select rating_avg from public.partner_profiles
             where user_id = '22222222-2222-2222-2222-222222222222') = 5.00
        and (select rating_count from public.partner_profiles
             where user_id = '22222222-2222-2222-2222-222222222222') = 1 then 'LOLOS' else 'GAGAL' end, 'UJI 3 rating_avg=5.00 & rating_count=1';
select test_id || ': ' || hasil as "UJI 3" from public._uji_functional_results where test_id = 'UJI 3';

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
  -- 4a sebagai pelanggan pemilik (identitas cocok) -> yang diuji adalah
  -- ILEGALITAS transisi, bukan identitas.
  -- (D-H2 — 6 Des 2026): atribusi SPESIFIK. transition_booking() 0008 §6
  -- menolak transisi tak dikenal dengan RAISE EXCEPTION (P0001)
  -- 'SEWAAN: transisi ilegal pending -> completed oleh customer'
  -- (dibuktikan probing langsung 6 Des 2026). Error lain -> GAGAL.
  perform set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
  -- Pelanggan mencoba pending -> completed langsung (ILEGAL).
  begin
    perform public.transition_booking(v_id, 'completed',
      '11111111-1111-1111-1111-111111111111', null);
    insert into public._uji_functional_results values ('UJI 4a', 'GAGAL', 'UJI 4a pending->completed oleh pelanggan: GAGAL (tidak ditolak!)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 4a pending->completed oleh pelanggan: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlstate = 'P0001' and sqlerrm like 'SEWAAN: transisi ilegal pending -> completed oleh customer%' then
      insert into public._uji_functional_results values ('UJI 4a', 'LOLOS', format('UJI 4a pending->completed oleh pelanggan: LOLOS (ditolak P0001: %s)', left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 4a pending->completed oleh pelanggan: LOLOS (ditolak P0001: %)', sqlerrm;
    else
      insert into public._uji_functional_results values ('UJI 4a', 'GAGAL', format('UJI 4a pending->completed oleh pelanggan: GAGAL (ditolak tapi bukan oleh validasi transisi, state=%s: %s)', sqlstate, left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 4a pending->completed oleh pelanggan: GAGAL (ditolak bukan oleh validasi transisi, state=%: %)', sqlstate, sqlerrm;
    end if;
  end;
  -- 4b sebagai mitra pemilik -> yang diuji adalah larangan mitra cancel.
  -- (D-H2 — 6 Des 2026): atribusi SPESIFIK. transition_booking() 0008 §6
  -- cabang pending/accepted -> cancelled menolak peran partner dengan
  -- RAISE EXCEPTION (P0001) 'SEWAAN: mitra tidak boleh membatalkan;
  -- hanya menolak saat pending' (dibuktikan probing langsung 6 Des 2026).
  perform set_config('sewaan.test_uid', '22222222-2222-2222-2222-222222222222', false);
  -- Pelanggan mencoba membatalkan booking orang lain? (booking ini miliknya;
  -- uji aktor salah: mitra mencoba cancel — ILEGAL karena mitra tak boleh cancel).
  begin
    perform public.transition_booking(v_id, 'cancelled',
      '22222222-2222-2222-2222-222222222222', null);
    insert into public._uji_functional_results values ('UJI 4b', 'GAGAL', 'UJI 4b mitra membatalkan: GAGAL (tidak ditolak!)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 4b mitra membatalkan: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlstate = 'P0001' and sqlerrm like 'SEWAAN: mitra tidak boleh membatalkan%' then
      insert into public._uji_functional_results values ('UJI 4b', 'LOLOS', format('UJI 4b mitra membatalkan: LOLOS (ditolak P0001: %s)', left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 4b mitra membatalkan: LOLOS (ditolak P0001: %)', sqlerrm;
    else
      insert into public._uji_functional_results values ('UJI 4b', 'GAGAL', format('UJI 4b mitra membatalkan: GAGAL (ditolak tapi bukan oleh larangan mitra-cancel, state=%s: %s)', sqlstate, left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 4b mitra membatalkan: GAGAL (ditolak bukan oleh larangan mitra-cancel, state=%: %)', sqlstate, sqlerrm;
    end if;
  end;
  -- Status booking kedua harus tetap pending.
  if (select status from public.bookings where id = v_id) = 'pending' then
    insert into public._uji_functional_results values ('UJI 4c', 'LOLOS', 'UJI 4c status tetap pending setelah 2x ilegal: LOLOS') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 4c status tetap pending setelah 2x ilegal: LOLOS';
  else
    insert into public._uji_functional_results values ('UJI 4c', 'GAGAL', 'UJI 4c status tetap pending setelah 2x ilegal: GAGAL') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 4c status tetap pending setelah 2x ilegal: GAGAL';
  end if;
end $$;

-- ============================================================================
-- UJI 4-CTRL (D-H2 — 6 Des 2026): KONTROL SENSITIVITAS untuk UJI 4a/4b.
--   4a/4b membuktikan transition_booking() MENOLAK transisi ilegal; kontrol
--   ini membuktikan fungsi yang sama MENGIZINKAN transisi legal — bila
--   fungsi menolak SEMUA panggilan (mis. validasi rusak jadi reject-all),
--   kontrol ini GAGAL dan 4a/4b ketahuan vacuous. Booking uji dipakai lalu
--   DIKEMBALIKAN ke pending lewat flag internal (is_internal() — pola yang
--   sama dipakai transition_booking sendiri); counter tidak tersentuh
--   (bookings_counter_trigger hanya bereaksi ke completed/cancelled dari
--   disputed, 0003:120-140). Notifikasi + history pending->accepted yang
--   terbentuk tidak memengaruhi uji lain (UJI 2e menghitung history
--   booking PERTAMA saja).
--   CATATAN: kontrol "matikan guard" ala DROP TRIGGER tidak berlaku di
--   sini — guard 4a/4b ADALAH badan fungsi transition_booking() itu
--   sendiri, bukan trigger/policy. Prosedur manual padanannya (TIDAK
--   diotomasi: menukar badan fungsi berisiko meninggalkan stub permisif
--   bila sesi mati di tengah jalan): (1) simpan definisi
--   pg_get_functiondef('public.transition_booking(uuid, booking_status,
--   uuid, text)'); (2) CREATE OR REPLACE dengan badan yang langsung
--   UPDATE status tanpa validasi (set flag internal dulu); (3) panggil
--   pending->completed — harus BERHASIL; (4) kembalikan definisi simpanan
--   dan kembalikan status booking ke pending; (5) verifikasi UJI 4a
--   menolak lagi.
-- ============================================================================
do $$
declare
  v_id uuid := (select id from _uji_booking2);
  v_s booking_status;
  v_ok boolean := false;
begin
  perform set_config('sewaan.test_uid', '22222222-2222-2222-2222-222222222222', false);
  perform set_config('request.jwt.claims', '{"role":"authenticated"}', false);
  begin
    select status into v_s from public.transition_booking(v_id, 'accepted',
      '22222222-2222-2222-2222-222222222222', null);
    if v_s = 'accepted' then v_ok := true; end if;
  exception when others then
    insert into public._uji_functional_results values ('UJI 4-CTRL', 'GAGAL', format('UJI 4-CTRL transisi legal pending->accepted DITOLAK (state=%s: %s) — transition_booking menolak semua, UJI 4a/4b vacuous!', sqlstate, left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 4-CTRL transisi legal: GAGAL (ditolak: %)', sqlerrm;
    return;
  end;
  -- Kembalikan booking ke pending (flag internal, guard dilewati sah).
  begin
    perform set_config('sewaan.internal_update', 'true', true);
    update public.bookings set status = 'pending' where id = v_id;
    perform set_config('sewaan.internal_update', 'false', true);
  exception when others then
    begin perform set_config('sewaan.internal_update', 'false', true); exception when others then null; end;
    insert into public._uji_functional_results values ('UJI 4-CTRL', 'GAGAL', format('UJI 4-CTRL transisi legal BERHASIL tapi status gagal dikembalikan ke pending: %s', left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 4-CTRL pemulihan status: GAGAL (%)', sqlerrm;
    return;
  end;
  if v_ok and (select status from public.bookings where id = v_id) = 'pending' then
    insert into public._uji_functional_results values ('UJI 4-CTRL', 'LOLOS', 'UJI 4-CTRL transisi legal pending->accepted BERHASIL lalu status dikembalikan ke pending') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 4-CTRL transisi legal: LOLOS (diterima, status dipulihkan ke pending)';
  else
    insert into public._uji_functional_results values ('UJI 4-CTRL', 'GAGAL', 'UJI 4-CTRL status akhir bukan pending setelah pemulihan') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 4-CTRL status akhir bukan pending: GAGAL';
  end if;
end $$;

\echo '--- UJI 5: update status LANGSUNG harus ditolak guard trigger ---'
-- (D-H2 — 6 Des 2026): atribusi SPESIFIK. Dijalankan sebagai postgres
-- (superuser, RLS dilewati) sehingga UPDATE mencapai guard trigger
-- bookings_update_guard. guard_bookings_update() 0008 §8 menolak kolom
-- terlarang dengan RAISE EXCEPTION (P0001)
-- 'SEWAAN: kolom booking {status} hanya diubah lewat transition_booking()'
-- (dibuktikan probing langsung 6 Des 2026). Error lain -> GAGAL.
do $$
declare
  v_id uuid := (select id from _uji_booking2);
begin
  begin
    update public.bookings set status = 'completed' where id = v_id;
    insert into public._uji_functional_results values ('UJI 5', 'GAGAL', 'UJI 5 update status langsung: GAGAL (tidak ditolak!)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 5 update status langsung: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlstate = 'P0001' and sqlerrm like '%kolom booking {status} hanya diubah lewat transition_booking()%' then
      insert into public._uji_functional_results values ('UJI 5', 'LOLOS', format('UJI 5 update status langsung: LOLOS (ditolak guard P0001: %s)', left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 5 update status langsung: LOLOS (ditolak guard P0001: %)', sqlerrm;
    else
      insert into public._uji_functional_results values ('UJI 5', 'GAGAL', format('UJI 5 update status langsung: GAGAL (ditolak tapi bukan oleh guard_bookings_update, state=%s: %s)', sqlstate, left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 5 update status langsung: GAGAL (ditolak bukan oleh guard, state=%: %)', sqlstate, sqlerrm;
    end if;
  end;
end $$;

-- ============================================================================
-- UJI 5-POS (D-H2 — 6 Des 2026): KONTROL POSITIF guard_bookings_update.
--   Temuan audit: bila guard menolak SEMUA update, UJI 5 tetap LOLOS dan
--   tidak ada tes lain untuk jalur allow. Kontrol ini membuktikan jalur
--   allow guard HIDUP, di LEVEL TRIGGER (bukan lewat API — TIDAK ADA policy
--   UPDATE bookings untuk klien, 0002:242, jadi update notes memang mati
--   lewat API; yang diuji di sini adalah logika allow guard itu sendiri):
--   (a) pelanggan pemilik (auth.uid() = customer_id booking, lewat stub
--       sewaan.test_uid) BOLEH mengubah notes — dibuktikan probing 6 Des
--       2026; (b) BUKAN pemilik DITOLAK guard dengan P0001 'SEWAAN: hanya
--       pelanggan pemilik yang boleh mengubah catatan'. Dijalankan sebagai
--       postgres (RLS dilewati) agar yang diuji murni guard, bukan policy.
--   Notes dikembalikan ke NULL sesudahnya agar fixture bersih.
-- ============================================================================
do $$
declare
  v_id uuid := (select id from _uji_booking2);
  v_owner_ok boolean := false;
  v_nonowner_ok boolean := false;
  v_err text := '';
begin
  -- (a) pemilik mengubah notes -> HARUS BERHASIL.
  perform set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
  begin
    update public.bookings set notes = 'catatan uji pemilik' where id = v_id;
    if (select notes from public.bookings where id = v_id) = 'catatan uji pemilik' then
      v_owner_ok := true;
    end if;
    update public.bookings set notes = null where id = v_id;
  exception when others then
    v_err := format('notes pemilik ditolak (state=%s: %s)', sqlstate, left(sqlerrm, 100));
  end;
  -- (b) bukan pemilik mengubah notes -> HARUS DITOLAK guard (P0001).
  perform set_config('sewaan.test_uid', '22222222-2222-2222-2222-222222222222', false);
  begin
    update public.bookings set notes = 'catatan mitra' where id = v_id;
    v_err := 'notes bukan-pemilik TIDAK ditolak (guard allow-all!)';
  exception when others then
    if sqlstate = 'P0001' and sqlerrm like 'SEWAAN: hanya pelanggan pemilik yang boleh mengubah catatan%' then
      v_nonowner_ok := true;
    else
      v_err := format('notes bukan-pemilik ditolak bukan oleh guard (state=%s: %s)', sqlstate, left(sqlerrm, 100));
    end if;
  end;
  if v_owner_ok and v_nonowner_ok then
    insert into public._uji_functional_results values ('UJI 5-POS', 'LOLOS', 'UJI 5-POS notes pemilik diizinkan + notes bukan-pemilik ditolak guard (jalur allow guard hidup)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 5-POS jalur allow guard: LOLOS';
  else
    insert into public._uji_functional_results values ('UJI 5-POS', 'GAGAL', format('UJI 5-POS jalur allow guard: GAGAL (pemilik_ok=%s, bukan_pemilik_ok=%s) %s', v_owner_ok, v_nonowner_ok, v_err)) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 5-POS jalur allow guard: GAGAL (pemilik_ok=%, bukan_pemilik_ok=%) %', v_owner_ok, v_nonowner_ok, v_err;
  end if;
end $$;

-- ============================================================================
-- UJI 5-CTRL (D-H2 — 6 Des 2026): KONTROL NEGATIF guard_bookings_update.
--   Matikan SEMENTARA trigger bookings_update_guard (DISABLE TRIGGER),
--   lalu update status HARUS BERHASIL — bila tetap ditolak dengan pesan
--   guard yang sama, kontrol GAGAL (UJI 5 tidak sensitif terhadap guard).
--   Trigger counter bookings_counter ikut dimatikan sementara agar update
--   pending->completed di dalam kontrol tidak menaikkan total_jobs /
--   total_bookings (0003:120-140); kedua trigger dinyalakan kembali dan
--   pemulihan DIVERIFIKASI dengan re-probe (update status harus ditolak
--   guard lagi) + status akhir harus pending. Pola pulih-di-semua-jalur
--   meniru R-RPC-06 (test_rpc_verify_proof.sql).
-- ============================================================================
do $$
declare
  v_id uuid := (select id from _uji_booking2);
  v_reject_ok boolean := false;
  v_trig_ok boolean;
begin
  alter table public.bookings disable trigger bookings_update_guard;
  alter table public.bookings disable trigger bookings_counter;
  begin
    update public.bookings set status = 'completed' where id = v_id;
    if (select status from public.bookings where id = v_id) <> 'completed' then
      raise exception 'SEWAAN-CTRL: status tidak berubah meski guard dimatikan';
    end if;
    update public.bookings set status = 'pending' where id = v_id;
  exception when others then
    begin alter table public.bookings enable trigger bookings_update_guard; exception when others then null; end;
    begin alter table public.bookings enable trigger bookings_counter; exception when others then null; end;
    begin
      perform set_config('sewaan.internal_update', 'true', true);
      update public.bookings set status = 'pending' where id = v_id;
      perform set_config('sewaan.internal_update', 'false', true);
    exception when others then null; end;
    insert into public._uji_functional_results values ('UJI 5-CTRL', 'GAGAL', format('UJI 5-CTRL update status tetap ditolak saat guard dimatikan: %s', left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 5-CTRL guard dimatikan tapi update tetap ditolak: GAGAL (%)', sqlerrm;
    return;
  end;
  -- Nyalakan kembali kedua trigger, lalu re-probe penolakan guard.
  alter table public.bookings enable trigger bookings_update_guard;
  alter table public.bookings enable trigger bookings_counter;
  begin
    update public.bookings set status = 'completed' where id = v_id;
    begin
      perform set_config('sewaan.internal_update', 'true', true);
      update public.bookings set status = 'pending' where id = v_id;
      perform set_config('sewaan.internal_update', 'false', true);
    exception when others then null; end;
    insert into public._uji_functional_results values ('UJI 5-CTRL', 'GAGAL', 'UJI 5-CTRL update status TIDAK ditolak setelah trigger dinyalakan kembali (guard tidak pulih!)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 5-CTRL guard tidak pulih setelah re-enable: GAGAL';
    return;
  exception when others then
    if sqlstate = 'P0001' and sqlerrm like '%kolom booking {status} hanya diubah lewat transition_booking()%' then
      v_reject_ok := true;
    end if;
  end;
  select (select tgenabled = 'O' from pg_trigger where tgrelid = 'public.bookings'::regclass and tgname = 'bookings_update_guard')
     and (select tgenabled = 'O' from pg_trigger where tgrelid = 'public.bookings'::regclass and tgname = 'bookings_counter')
    into v_trig_ok;
  if v_reject_ok and v_trig_ok and (select status from public.bookings where id = v_id) = 'pending' then
    insert into public._uji_functional_results values ('UJI 5-CTRL', 'LOLOS', 'UJI 5-CTRL guard dimatikan -> update status BERHASIL; trigger+counter pulih, re-probe ditolak guard, status pending') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 5-CTRL: LOLOS (sensitif terhadap guard, pemulihan terverifikasi)';
  else
    insert into public._uji_functional_results values ('UJI 5-CTRL', 'GAGAL', format('UJI 5-CTRL pemulihan tidak lengkap (re-probe guard=%s, trigger aktif=%s, status=%s)', v_reject_ok, v_trig_ok, (select status from public.bookings where id = v_id))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 5-CTRL pemulihan tidak lengkap: GAGAL';
  end if;
end $$;

\echo '--- UJI 6: idempotency payment (duplikat key ditolak) ---'
insert into public.payments (booking_id, method, status, amount, gateway, idempotency_key)
select id, 'cash', 'unpaid', 100000, null, 'uji-idempotency-001' from _uji_booking2;

do $$
begin
  begin
    insert into public.payments (booking_id, method, status, amount, gateway, idempotency_key)
    select id, 'cash', 'unpaid', 100000, null, 'uji-idempotency-001' from _uji_booking2;
    insert into public._uji_functional_results values ('UJI 6', 'GAGAL', 'UJI 6 duplikat idempotency_key: GAGAL (tidak ditolak!)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 6 duplikat idempotency_key: GAGAL (tidak ditolak!)';
  exception when unique_violation then
    insert into public._uji_functional_results values ('UJI 6', 'LOLOS', 'UJI 6 duplikat idempotency_key: LOLOS (unique violation)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 6 duplikat idempotency_key: LOLOS (unique violation)';
  end;
end $$;

\echo '--- UJI 7: transfer manual (buat + lampir bukti, status tak boleh diubah klien) ---'
-- TOCTOU BUKTI TRANSFER (I, P2 — 5 Des 2026; diperbarui P2 — 5 Des 2026;
-- dokumentasi pertahanan berlapis, BUKAN klaim bahwa risiko tertutup):
--   Lapis 1 — attach-time (guard D3, 0008 guard_payments_proof_update):
--     saat pelanggan melampirkan proof_storage_path, guard memeriksa format
--     <uid>/<booking_id>.<ext>, file ADA di storage.objects bucket
--     payment_proofs dengan owner_id = auth.uid(), dan path belum dipakai
--     pembayaran lain; unique partial index K12 menutup race dua attach
--     bersamaan (dibuktikan test_concurrency_proof_path.sh).
--   Lapis 2 — confirm-time ADA (sebelumnya "RENCANA, BELUM ADA"):
--     confirm-manual-payment kini memverifikasi ulang SEBELUM UPDATE:
--     booking pemilik, PROOF_REQUIRED, format path server-side,
--     keberadaan file di storage.objects (bucket payment_proofs) +
--     owner_id = customer_id booking, anti-pakai-ulang, dan amount =
--     total booking (P0 sedang memindahkan pemeriksaan ini ke RPC
--     public.verify_payment_proof agar tidak bergantung pada eksposur
--     skema storage di Data API). Lapis 2 MEMPERSEMPIT jendela, BUKAN
--     menutupnya penuh — lihat sisa risiko di bawah.
--   SISA RISIKO (jendela TOCTOU residual, tetap terbuka):
--     (a) antara verifikasi confirm-time dan UPDATE status, pemilik file
--         bisa menghapus/menimpa (re-upload konten berbeda ke path yang
--         sama — Storage tidak mengunci konten per path) TANPA lock atau
--         hash konten yang dibandingkan ulang; bukti yang dikonfirmasi
--         admin bisa jadi bukan bukti yang diverifikasi;
--     (b) penghapusan file setelah confirm tidak terdeteksi (tidak ada
--         pemeriksaan pasca-confirm). Mitigasi sementara: TIDAK ADA di DB;
--         andalkan proses manual admin memeriksa bukti sebelum confirm.
insert into public.payments (booking_id, method, status, amount, gateway, idempotency_key)
select id, 'bank_transfer', 'unpaid', 100000, 'manual', 'uji-manual-001' from _uji_booking2;

insert into public._uji_functional_results (test_id, hasil, detail)
select 'UJI 7a', case when exists (select 1 from public.payments where idempotency_key = 'uji-manual-001'
                    and method = 'bank_transfer' and gateway = 'manual' and status = 'unpaid') then 'LOLOS' else 'GAGAL' end, 'UJI 7a payment manual terbentuk';
select test_id || ': ' || hasil as "UJI 7a" from public._uji_functional_results where test_id = 'UJI 7a';

-- UJI 7b: path bebas format lama HARUS ditolak guard D3 (0008).
-- (D-H2 — 6 Des 2026): atribusi SPESIFIK. Dijalankan sebagai postgres
-- (RLS dilewati) sehingga UPDATE mencapai guard_payments_proof_update.
-- Path 'payment_proofs/uji/bukti.jpg' punya 3 segmen, bukan 2 — guard D3
-- (b) 0008 §2 menolak dengan RAISE EXCEPTION (P0001)
-- 'SEWAAN: path bukti tidak valid' (dibuktikan probing langsung 6 Des
-- 2026). Error lain -> GAGAL.
do $$
begin
  begin
    update public.payments set proof_storage_path = 'payment_proofs/uji/bukti.jpg'
      where idempotency_key = 'uji-manual-001';
    insert into public._uji_functional_results values ('UJI 7b', 'GAGAL', 'UJI 7b path bebas ditolak guard D3: GAGAL (tidak ditolak!)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 7b path bebas ditolak guard D3: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlstate = 'P0001' and sqlerrm like 'SEWAAN: path bukti tidak valid%' then
      insert into public._uji_functional_results values ('UJI 7b', 'LOLOS', format('UJI 7b path bebas ditolak guard D3: LOLOS (ditolak P0001: %s)', left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 7b path bebas ditolak guard D3: LOLOS (ditolak P0001: %)', sqlerrm;
    else
      insert into public._uji_functional_results values ('UJI 7b', 'GAGAL', format('UJI 7b path bebas ditolak guard D3: GAGAL (ditolak tapi bukan oleh guard D3, state=%s: %s)', sqlstate, left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 7b path bebas ditolak guard D3: GAGAL (ditolak bukan oleh guard D3, state=%: %)', sqlstate, sqlerrm;
    end if;
  end;
end $$;

-- ============================================================================
-- UJI 7b-CTRL (D-H2 — 6 Des 2026): KONTROL NEGATIF guard D3.
--   Matikan SEMENTARA trigger payments_proof_guard (DISABLE TRIGGER),
--   lalu update path bebas HARUS BERHASIL — bila tetap ditolak dengan
--   pesan D3 yang sama, kontrol GAGAL (UJI 7b tidak sensitif terhadap
--   guard). Path dikembalikan ke NULL selagi guard mati (nilai sebelum
--   kontrol; UJI 7b2 sesudahnya melampirkan bukti valid), trigger
--   dinyalakan kembali, dan pemulihan DIVERIFIKASI dengan re-probe
--   (path bebas harus ditolak D3 lagi). Pola pulih-di-semua-jalur meniru
--   R-RPC-06 (test_rpc_verify_proof.sql).
-- ============================================================================
do $$
declare
  v_reject_ok boolean := false;
  v_trig_ok boolean;
begin
  alter table public.payments disable trigger payments_proof_guard;
  begin
    update public.payments set proof_storage_path = 'payment_proofs/uji/bukti.jpg'
      where idempotency_key = 'uji-manual-001';
    if (select proof_storage_path from public.payments where idempotency_key = 'uji-manual-001') <> 'payment_proofs/uji/bukti.jpg' then
      raise exception 'SEWAAN-CTRL: path tidak tersimpan meski guard dimatikan';
    end if;
    update public.payments set proof_storage_path = null where idempotency_key = 'uji-manual-001';
  exception when others then
    begin alter table public.payments enable trigger payments_proof_guard; exception when others then null; end;
    begin update public.payments set proof_storage_path = null where idempotency_key = 'uji-manual-001'; exception when others then null; end;
    insert into public._uji_functional_results values ('UJI 7b-CTRL', 'GAGAL', format('UJI 7b-CTRL path bebas tetap ditolak saat guard dimatikan: %s', left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 7b-CTRL guard dimatikan tapi path tetap ditolak: GAGAL (%)', sqlerrm;
    return;
  end;
  alter table public.payments enable trigger payments_proof_guard;
  begin
    update public.payments set proof_storage_path = 'payment_proofs/uji/bukti.jpg'
      where idempotency_key = 'uji-manual-001';
    begin update public.payments set proof_storage_path = null where idempotency_key = 'uji-manual-001'; exception when others then null; end;
    insert into public._uji_functional_results values ('UJI 7b-CTRL', 'GAGAL', 'UJI 7b-CTRL path bebas TIDAK ditolak setelah trigger dinyalakan kembali (guard tidak pulih!)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 7b-CTRL guard tidak pulih setelah re-enable: GAGAL';
    return;
  exception when others then
    if sqlstate = 'P0001' and sqlerrm like 'SEWAAN: path bukti tidak valid%' then
      v_reject_ok := true;
    end if;
  end;
  select tgenabled = 'O' from pg_trigger
   where tgrelid = 'public.payments'::regclass and tgname = 'payments_proof_guard'
    into v_trig_ok;
  if v_reject_ok and v_trig_ok and (select proof_storage_path from public.payments where idempotency_key = 'uji-manual-001') is null then
    insert into public._uji_functional_results values ('UJI 7b-CTRL', 'LOLOS', 'UJI 7b-CTRL guard dimatikan -> path bebas BERHASIL; trigger pulih, re-probe ditolak D3, path kembali NULL') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 7b-CTRL: LOLOS (sensitif terhadap guard, pemulihan terverifikasi)';
  else
    insert into public._uji_functional_results values ('UJI 7b-CTRL', 'GAGAL', format('UJI 7b-CTRL pemulihan tidak lengkap (re-probe guard=%s, trigger aktif=%s, path=%s)', v_reject_ok, v_trig_ok, (select proof_storage_path from public.payments where idempotency_key = 'uji-manual-001'))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 7b-CTRL pemulihan tidak lengkap: GAGAL';
  end if;
end $$;

-- UJI 7b2: bukti VALID (format <uid>/<booking_id>.jpg + file storage
-- milik pelanggan) diizinkan.
insert into storage.objects (bucket_id, name, owner, owner_id)
select 'payment_proofs',
  '11111111-1111-1111-1111-111111111111/' || id::text || '.jpg',
  '11111111-1111-1111-1111-111111111111',
  '11111111-1111-1111-1111-111111111111'
from _uji_booking2;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
update public.payments set proof_storage_path =
  '11111111-1111-1111-1111-111111111111/' || (select id from _uji_booking2)::text || '.jpg'
  where idempotency_key = 'uji-manual-001';
insert into public._uji_functional_results (test_id, hasil, detail)
select 'UJI 7b2', case when (select proof_storage_path from public.payments
             where idempotency_key = 'uji-manual-001') =
               '11111111-1111-1111-1111-111111111111/' || (select id from _uji_booking2)::text || '.jpg' then 'LOLOS' else 'GAGAL' end, 'UJI 7b2 lampir bukti valid diizinkan';
select test_id || ': ' || hasil as "UJI 7b2" from public._uji_functional_results where test_id = 'UJI 7b2';

-- UJI 7c: klien ubah status jadi paid HARUS ditolak guard D1 (0008).
-- (D-H2 — 6 Des 2026): atribusi SPESIFIK. Dijalankan sebagai postgres
-- (RLS dilewati) sehingga UPDATE mencapai guard_payments_proof_update.
-- Allowlist D1 0008 §2 hanya mengizinkan pelanggan mengubah
-- proof_storage_path; perubahan status ditolak dengan RAISE EXCEPTION
-- (P0001) 'SEWAAN: pelanggan hanya boleh mengubah bukti transfer'
-- (dibuktikan probing langsung 6 Des 2026). Error lain -> GAGAL.
do $$
begin
  begin
    update public.payments set status = 'paid' where idempotency_key = 'uji-manual-001';
    insert into public._uji_functional_results values ('UJI 7c', 'GAGAL', 'UJI 7c klien ubah status jadi paid: GAGAL (tidak ditolak!)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 7c klien ubah status jadi paid: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlstate = 'P0001' and sqlerrm like 'SEWAAN: pelanggan hanya boleh mengubah bukti transfer%' then
      insert into public._uji_functional_results values ('UJI 7c', 'LOLOS', format('UJI 7c klien ubah status jadi paid: LOLOS (ditolak guard P0001: %s)', left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 7c klien ubah status jadi paid: LOLOS (ditolak guard P0001: %)', sqlerrm;
    else
      insert into public._uji_functional_results values ('UJI 7c', 'GAGAL', format('UJI 7c klien ubah status jadi paid: GAGAL (ditolak tapi bukan oleh allowlist D1, state=%s: %s)', sqlstate, left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 7c klien ubah status jadi paid: GAGAL (ditolak bukan oleh allowlist D1, state=%: %)', sqlstate, sqlerrm;
    end if;
  end;
end $$;

-- ============================================================================
-- UJI 7c-CTRL (D-H2 — 6 Des 2026): KONTROL NEGATIF allowlist D1.
--   Matikan SEMENTARA trigger payments_proof_guard (DISABLE TRIGGER),
--   lalu update status jadi paid HARUS BERHASIL — bila tetap ditolak
--   dengan pesan allowlist yang sama, kontrol GAGAL (UJI 7c tidak
--   sensitif terhadap guard). Status dikembalikan ke 'unpaid' selagi
--   guard mati (nilai sebelum kontrol), trigger dinyalakan kembali, dan
--   pemulihan DIVERIFIKASI dengan re-probe (ubah status harus ditolak
--   allowlist lagi). Pola pulih-di-semua-jalur meniru R-RPC-06.
-- ============================================================================
do $$
declare
  v_reject_ok boolean := false;
  v_trig_ok boolean;
begin
  alter table public.payments disable trigger payments_proof_guard;
  begin
    update public.payments set status = 'paid' where idempotency_key = 'uji-manual-001';
    if (select status from public.payments where idempotency_key = 'uji-manual-001') <> 'paid' then
      raise exception 'SEWAAN-CTRL: status tidak berubah meski guard dimatikan';
    end if;
    update public.payments set status = 'unpaid' where idempotency_key = 'uji-manual-001';
  exception when others then
    begin alter table public.payments enable trigger payments_proof_guard; exception when others then null; end;
    begin update public.payments set status = 'unpaid' where idempotency_key = 'uji-manual-001'; exception when others then null; end;
    insert into public._uji_functional_results values ('UJI 7c-CTRL', 'GAGAL', format('UJI 7c-CTRL ubah status tetap ditolak saat guard dimatikan: %s', left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 7c-CTRL guard dimatikan tapi status tetap ditolak: GAGAL (%)', sqlerrm;
    return;
  end;
  alter table public.payments enable trigger payments_proof_guard;
  begin
    update public.payments set status = 'paid' where idempotency_key = 'uji-manual-001';
    begin update public.payments set status = 'unpaid' where idempotency_key = 'uji-manual-001'; exception when others then null; end;
    insert into public._uji_functional_results values ('UJI 7c-CTRL', 'GAGAL', 'UJI 7c-CTRL ubah status TIDAK ditolak setelah trigger dinyalakan kembali (guard tidak pulih!)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 7c-CTRL guard tidak pulih setelah re-enable: GAGAL';
    return;
  exception when others then
    if sqlstate = 'P0001' and sqlerrm like 'SEWAAN: pelanggan hanya boleh mengubah bukti transfer%' then
      v_reject_ok := true;
    end if;
  end;
  select tgenabled = 'O' from pg_trigger
   where tgrelid = 'public.payments'::regclass and tgname = 'payments_proof_guard'
    into v_trig_ok;
  if v_reject_ok and v_trig_ok and (select status from public.payments where idempotency_key = 'uji-manual-001') = 'unpaid' then
    insert into public._uji_functional_results values ('UJI 7c-CTRL', 'LOLOS', 'UJI 7c-CTRL guard dimatikan -> ubah status BERHASIL; trigger pulih, re-probe ditolak allowlist D1, status kembali unpaid') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 7c-CTRL: LOLOS (sensitif terhadap guard, pemulihan terverifikasi)';
  else
    insert into public._uji_functional_results values ('UJI 7c-CTRL', 'GAGAL', format('UJI 7c-CTRL pemulihan tidak lengkap (re-probe guard=%s, trigger aktif=%s, status=%s)', v_reject_ok, v_trig_ok, (select status from public.payments where idempotency_key = 'uji-manual-001'))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'UJI 7c-CTRL pemulihan tidak lengkap: GAGAL';
  end if;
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
    insert into public._uji_functional_results values ('UJI 8', 'LOLOS', 'UJI 8 auto_cancel_stale_pending membatalkan 1 booking: LOLOS') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 8 auto_cancel_stale_pending membatalkan 1 booking: LOLOS';
  else
    insert into public._uji_functional_results values ('UJI 8', 'GAGAL', 'UJI 8 auto_cancel_stale_pending membatalkan 1 booking: GAGAL (n=%, status=%)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'UJI 8 auto_cancel_stale_pending membatalkan 1 booking: GAGAL (n=%, status=%)', n, v_status;
  end if;
end $$;

\echo '--- UJI F-VIEW-SVC: service_role dapat membaca view partner_profiles_public ---'
-- (I, P2 — 5 Des 2026): GRANT SELECT atas view ini di 0008:984 HANYA
-- untuk anon + authenticated — service_role TIDAK ada. Belum ada pemanggil
-- service-role atas view ini hari ini (grep lib/ + supabase/functions/:
-- tidak ada query partner_profiles/partner_profiles_public dari
-- service_role), jadi ini belum memutus alur yang berjalan — TETAPI
-- GRANT itu diperlukan sebagai koreksi 0008 (usulan baris persis ada di
-- laporan P2/P3 2026-12-05). Uji ini SENGAJA akan GAGAL sampai revisi
-- 0008 diterapkan; JANGAN sembunyikan dengan mengeluarkannya dari gerbang.
-- CATATAN masking: run_local_tests.sh langkah 3b dulu memberi GRANT atas
-- 'ALL TABLES' (mencakup view) sehingga uji ini akan lolos palsu — 3b
-- kini HANYA memberi grant atas tabel dasar (relkind='r'), agar uji ini
-- benar-benar menguji GRANT dari 0008. Di Cloud, service_role punya hak
-- bawaan atas objek public — lolos lokal TIDAK membuktikan perilaku Cloud.
set session authorization service_role;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
do $$
declare v_n int;
begin
  begin
    select count(*) into v_n from public.partner_profiles_public;
    if v_n >= 1 then
      insert into public._uji_functional_results values ('F-VIEW-SVC', 'LOLOS', format('service_role membaca view: %s baris verified', v_n))
        on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
      raise notice 'F-VIEW-SVC service_role baca view: LOLOS (% baris)', v_n;
    else
      insert into public._uji_functional_results values ('F-VIEW-SVC', 'GAGAL', 'service_role membaca view: 0 baris (harap >=1)')
        on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
      raise notice 'F-VIEW-SVC service_role baca view: GAGAL (0 baris)';
    end if;
  exception when others then
    insert into public._uji_functional_results values ('F-VIEW-SVC', 'GAGAL', 'service_role TIDAK BISA membaca view (GRANT service_role hilang di 0008:984 — menunggu revisi 0008): ' || left(sqlerrm, 100))
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'F-VIEW-SVC service_role baca view: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;

\echo '--- UJI 9: format kode booking ---'
insert into public._uji_functional_results (test_id, hasil, detail)
select 'UJI 9', case when (select booking_code from public.bookings
             where id = (select id from _uji_booking)) ~ '^SWN-[0-9]{8}-[0-9]{4,}$' then 'LOLOS' else 'GAGAL' end, 'UJI 9 kode SWN-YYYYMMDD-XXXX';
select test_id || ': ' || hasil as "UJI 9" from public._uji_functional_results where test_id = 'UJI 9';

-- Bersihkan GUC identitas simulasi agar file uji berikutnya mulai bersih.
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

-- Ringkasan + GERBANG (G): gagalkan file ini bila ada satu pun GAGAL.
select test_id, hasil, detail from public._uji_functional_results order by test_id;
select 'UJI FUNGSIONAL LOLOS: ' || count(*) from public._uji_functional_results where hasil = 'LOLOS';
select 'UJI FUNGSIONAL GAGAL: ' || count(*) from public._uji_functional_results where hasil = 'GAGAL';
do $$
begin
  if exists (select 1 from public._uji_functional_results where hasil = 'GAGAL') then
    raise exception 'SEWAAN: ada uji fungsional GAGAL (lihat public._uji_functional_results) — suite DIHENTIKAN';
  end if;
end $$;
