-- ============================================================================
-- SEWAAN — Uji RPC confirm_manual_payment (A-H1, FASE 1) — lokal, PostgreSQL 16.
-- Dijalankan SETELAH migrasi 0001-0008 (+ fragmen A-H1 yang sudah
-- diintegrasikan koordinator sebagai § baru 0008) + test_rpc_verify_proof.sql,
-- dalam SATU sesi psql sebagai superuser postgres. PRASYARAT: fungsi
-- public.confirm_manual_payment(uuid, uuid) SUDAH ADA (bila belum
-- diintegrasikan, terapkan dulu /tmp/phase1/a-h1-rpc.sql SETELAH 0008).
-- WIRING RUNNER (diusulkan, belum dipasang — run_local_tests.sh milik
-- koordinator): tambahkan sebagai langkah 9e, setelah uji RPC verify
-- (langkah 9c/9d):
--   echo "== 9e. Uji RPC confirm_manual_payment (A-H1) =="
--   $PSQL -d "$DB" -f "$APP_DIR/supabase/tests/test_rpc_confirm_manual_payment.sql" || exit 1
--   echo "== 9f. Gerbang: tidak boleh ada uji confirm GAGAL (G) + tepat 15 =="
--   gate_no_failures "$DB" public._uji_cfm_results || exit 1
--   gate_nonempty "$DB" public._uji_cfm_results 15 exact || exit 1
--   (Nama file akhir + penomoran langkah diputuskan koordinator; file ini
--   disimpan sementara di /tmp/phase1/a-h1-tests.sql.)
--
-- SIMULASI PERAN (pola yang sama seperti test_rpc_verify_proof.sql dan
-- test_security_0008.sql):
--  * SET SESSION AUTHORIZATION <peran> + GUC stub sewaan.test_uid
--    (= auth.uid()) dan request.jwt.claims (= klaim JWT).
--  * Setiap uji mencatat ID + LOLOS/GAGAL + detail ke
--    public._uji_cfm_results; ringkasan + GERBANG di akhir file (DO block
--    me-raise bila ada GAGAL, seperti test_functional.sql).
--  * Pernyataan yang HARUS gagal dibungkus DO ... EXCEPTION agar psql
--    (ON_ERROR_STOP=1) tidak menghentikan suite.
--
-- KONTEKS PostgREST (PENTING — lihat juga header a-h1-rpc.sql): UPDATE
-- di dalam RPC memicu guard_payments_proof_update (0008 §2) yang
-- bypass-nya is_service_role() ATAU is_internal(). is_service_role()
-- membaca GUC request.jwt.claims yang DIATUR PostgREST dari JWT
-- service_role pada setiap request RPC. Karena itu SETIAP pemanggilan
-- confirm di file ini (kecuali R-CFM-03/04/12 yang memang menguji
-- penolakan) DIDAHULUI:
--   select set_config('request.jwt.claims', '{"role":"service_role"}', false);
-- R-CFM-12 membuktikan bahwa TANPA GUC itu guard menolak (fail-closed).
--
-- IDEMPOTENSI FILE: confirm MENGUBAH state (tidak seperti verify yang
-- read-only). Agar file dapat dijalankan ulang di DB yang sama, blok
-- "Reset fixture" di bawah menghapus jejak (payment_events /
-- admin_activity_logs / notifications) fixture ini dan mengembalikan
-- payment fixture ke unpaid SEBELUM uji berjalan.
--
-- KETERBATASAN (baca sebelum menilai hasil):
--  * Ini membuktikan RPC SQL berjalan di Postgres LOKAL (PG16) + GRANT +
--    guard — BUKAN bukti RPC berjalan di Cloud (butuh gerbang
--    S-D3-cloud + uji confirm end-to-end). Stub storage.objects mengisi
--    owner DAN owner_id (R-1 tetap UNVERIFIED untuk upload nyata).
--  * Konkurensi DUA SESI bersamaan TIDAK dapat diuji dalam satu sesi
--    psql — dibuktikan skrip terpisah /tmp/phase1/a-h1-concurrency.sh
--    (dua sesi psql, kunci FOR UPDATE). R-CFM-07 di sini hanya
--    membuktikan confirm KEDUA secara sekuensial ditolak + event tetap 1.
--  * R-CFM-11 (BOOKING_MISMATCH) memakai keadaan booking menggantung
--    yang TIDAK MUNGKIN lewat API (FK payments.booking_id RESTRICT) —
--    dibuat sementara sebagai superuser dengan session_replication_role
--    = 'replica' di dalam transaksi DO itu saja.
-- ============================================================================

drop table if exists public._uji_cfm_results;
create table public._uji_cfm_results (
  test_id text primary key,
  hasil text not null check (hasil in ('LOLOS', 'GAGAL')),
  detail text
);
grant select, insert, update, delete on public._uji_cfm_results
  to anon, authenticated, service_role;

-- ---------- Fixture uji confirm (UUID tetap, prefix b, tidak bentrok
--    dengan fixture test_rpc_verify_proof.sql yang memakai c/d/e/f/a) ----------
insert into auth.users (id, email) values
  ('b1111111-1111-1111-1111-111111111111', 'cfm-admin@contoh.id'),
  ('b2222222-2222-2222-2222-222222222222', 'cfm-pelanggan@contoh.id'),
  ('b3333333-3333-3333-3333-333333333333', 'cfm-pelanggan-lain@contoh.id'),
  ('b4444444-4444-4444-4444-444444444444', 'cfm-mitra@contoh.id')
on conflict (id) do nothing;

insert into public.users (id, role, full_name) values
  ('b1111111-1111-1111-1111-111111111111', 'admin', 'CFM Admin'),
  ('b2222222-2222-2222-2222-222222222222', 'customer', 'CFM Pelanggan'),
  ('b3333333-3333-3333-3333-333333333333', 'customer', 'CFM Pelanggan Lain'),
  ('b4444444-4444-4444-4444-444444444444', 'partner', 'CFM Mitra')
on conflict (id) do nothing;

insert into public.categories (id, name, slug) values
  ('b5555555-5555-5555-5555-555555555555', 'CFM Uji', 'cfm-uji')
on conflict (id) do nothing;

insert into public.services (id, category_id, name, slug, base_price) values
  ('b6666666-6666-6666-6666-666666666666', 'b5555555-5555-5555-5555-555555555555', 'CFM Layanan Uji', 'cfm-layanan-uji', 100000)
on conflict (id) do nothing;

insert into public.partner_profiles (id, user_id, display_name, verification_status, is_online, base_lat, base_lng)
values ('b7777777-7777-7777-7777-777777777777', 'b4444444-4444-4444-4444-444444444444', 'CFM Mitra', 'pending', true, -6.2000, 106.8000)
on conflict (id) do nothing;

insert into public.partner_services (id, partner_id, service_id, price)
values ('b8888888-8888-8888-8888-888888888888', 'b7777777-7777-7777-7777-777777777777', 'b6666666-6666-6666-6666-666666666666', 100000)
on conflict (id) do nothing;

-- Booking B1..B6 (semua milik C1, harga 100000 — sesuai guard harga §8).
insert into public.bookings
  (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
   service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
select v.id, 'b2222222-2222-2222-2222-222222222222',
  'b7777777-7777-7777-7777-777777777777', 'b8888888-8888-8888-8888-888888888888',
  'Jl. Uji CFM No. 1', now() + interval '2 hours',
  100000, 0, 100000, 0, 100000, 'bank_transfer'
from (values
  ('b9999991-9999-9999-9999-999999999991'::uuid),
  ('b9999992-9992-9992-9992-999999999992'::uuid),
  ('b9999993-9993-9993-9993-999999999993'::uuid),
  ('b9999994-9994-9994-9994-999999999994'::uuid),
  ('b9999995-9995-9995-9995-999999999995'::uuid),
  ('b9999996-9996-9996-9996-999999999996'::uuid)
) as v(id)
on conflict (id) do nothing;

-- Payment fixture (lihat komentar tiap baris).
-- P1: valid -> R-CFM-01 sukses. P2: valid -> R-CFM-02 service_role.
-- P3: tanpa file -> R-CFM-08 PROOF_NOT_FOUND. P4: owner salah -> R-CFM-09.
-- P5: path .exe -> R-CFM-10 PROOF_PATH_INVALID. P6: valid -> R-CFM-05
-- (bukan admin). P7: valid -> R-CFM-06 (admin NULL). P9: valid ->
-- R-CFM-12 (tanpa claims GUC). P10: amount 50000 -> R-CFM-14
-- AMOUNT_MISMATCH. P11: valid -> R-CFM-07 confirm ganda sekuensial.
-- P8 (BOOKING_MISMATCH) dibuat DI DALAM R-CFM-11, bukan di sini.
insert into public.payments
  (id, booking_id, method, status, amount, gateway, idempotency_key, proof_storage_path)
values
  ('ba111111-1111-1111-1111-111111111111', 'b9999991-9999-9999-9999-999999999991', 'bank_transfer', 'unpaid', 100000, 'manual', 'cfm-pay-1', 'b2222222-2222-2222-2222-222222222222/b9999991-9999-9999-9999-999999999991.jpg'),
  ('ba222222-2222-2222-2222-222222222222', 'b9999992-9992-9992-9992-999999999992', 'bank_transfer', 'unpaid', 100000, 'manual', 'cfm-pay-2', 'b2222222-2222-2222-2222-222222222222/b9999992-9992-9992-9992-999999999992.jpg'),
  ('ba333333-3333-3333-3333-333333333333', 'b9999993-9993-9993-9993-999999999993', 'bank_transfer', 'unpaid', 100000, 'manual', 'cfm-pay-3', 'b2222222-2222-2222-2222-222222222222/b9999993-9993-9993-9993-999999999993.jpg'),
  ('ba444444-4444-4444-4444-444444444444', 'b9999994-9994-9994-9994-999999999994', 'bank_transfer', 'unpaid', 100000, 'manual', 'cfm-pay-4', 'b2222222-2222-2222-2222-222222222222/b9999994-9994-9994-9994-999999999994.jpg'),
  ('ba555555-5555-5555-5555-555555555555', 'b9999994-9994-9994-9994-999999999994', 'bank_transfer', 'unpaid', 100000, 'manual', 'cfm-pay-5', 'b2222222-2222-2222-2222-222222222222/b9999994-9994-9994-9994-999999999994.exe'),
  ('ba666666-6666-6666-6666-666666666666', 'b9999995-9995-9995-9995-999999999995', 'bank_transfer', 'unpaid', 100000, 'manual', 'cfm-pay-6', 'b2222222-2222-2222-2222-222222222222/b9999995-9995-9995-9995-999999999995.jpg'),
  ('ba777777-7777-7777-7777-777777777777', 'b9999995-9995-9995-9995-999999999995', 'bank_transfer', 'unpaid', 100000, 'manual', 'cfm-pay-7', 'b2222222-2222-2222-2222-222222222222/b9999995-9995-9995-9995-999999999995.png'),
  ('ba999999-9999-9999-9999-999999999999', 'b9999996-9996-9996-9996-999999999996', 'bank_transfer', 'unpaid', 100000, 'manual', 'cfm-pay-9', 'b2222222-2222-2222-2222-222222222222/b9999996-9996-9996-9996-999999999996.jpg'),
  ('baaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa', 'b9999991-9999-9999-9999-999999999991', 'bank_transfer', 'unpaid', 50000, 'manual', 'cfm-pay-10', 'b2222222-2222-2222-2222-222222222222/b9999991-9999-9999-9999-999999999991.png'),
  ('babbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb', 'b9999996-9996-9996-9996-999999999996', 'bank_transfer', 'unpaid', 100000, 'manual', 'cfm-pay-11', 'b2222222-2222-2222-2222-222222222222/b9999996-9996-9996-9996-999999999996.png')
on conflict (id) do nothing;

-- File storage fixture (owner DAN owner_id diisi, seperti test_rpc_verify_proof).
-- P1/P2/P6/P7/P9/P10/P11: valid. P3: tanpa objek. P4: owner_id = C2.
-- P5: tanpa objek (path sudah ditolak di langkah format).
insert into storage.objects (bucket_id, name, owner, owner_id)
select v.bucket_id, v.name, v.owner, v.owner_id
from (values
  ('payment_proofs', 'b2222222-2222-2222-2222-222222222222/b9999991-9999-9999-9999-999999999991.jpg',
   'b2222222-2222-2222-2222-222222222222'::uuid, 'b2222222-2222-2222-2222-222222222222'),
  ('payment_proofs', 'b2222222-2222-2222-2222-222222222222/b9999992-9992-9992-9992-999999999992.jpg',
   'b2222222-2222-2222-2222-222222222222'::uuid, 'b2222222-2222-2222-2222-222222222222'),
  ('payment_proofs', 'b2222222-2222-2222-2222-222222222222/b9999994-9994-9994-9994-999999999994.jpg',
   'b3333333-3333-3333-3333-333333333333'::uuid, 'b3333333-3333-3333-3333-333333333333'),
  ('payment_proofs', 'b2222222-2222-2222-2222-222222222222/b9999995-9995-9995-9995-999999999995.jpg',
   'b2222222-2222-2222-2222-222222222222'::uuid, 'b2222222-2222-2222-2222-222222222222'),
  ('payment_proofs', 'b2222222-2222-2222-2222-222222222222/b9999995-9995-9995-9995-999999999995.png',
   'b2222222-2222-2222-2222-222222222222'::uuid, 'b2222222-2222-2222-2222-222222222222'),
  ('payment_proofs', 'b2222222-2222-2222-2222-222222222222/b9999996-9996-9996-9996-999999999996.jpg',
   'b2222222-2222-2222-2222-222222222222'::uuid, 'b2222222-2222-2222-2222-222222222222'),
  ('payment_proofs', 'b2222222-2222-2222-2222-222222222222/b9999996-9996-9996-9996-999999999996.png',
   'b2222222-2222-2222-2222-222222222222'::uuid, 'b2222222-2222-2222-2222-222222222222'),
  ('payment_proofs', 'b2222222-2222-2222-2222-222222222222/b9999991-9999-9999-9999-999999999991.png',
   'b2222222-2222-2222-2222-222222222222'::uuid, 'b2222222-2222-2222-2222-222222222222')
) as v(bucket_id, name, owner, owner_id)
where not exists (
  select 1 from storage.objects o
   where o.bucket_id = v.bucket_id and o.name = v.name
);

-- ---------- Reset fixture (idempotensi jalan ulang file) ----------
-- Hapus jejak confirm dari jalan sebelumnya + kembalikan payment ke unpaid.
-- UPDATE status paid -> unpaid di sini MEMICU guard_payments_proof_update
-- (0008 §2) — karena itu GUC konteks PostgREST service_role diatur
-- DULU (bypass guard via is_service_role, sama seperti jalur produksi).
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
delete from public.payment_events where payment_id in (
  'ba111111-1111-1111-1111-111111111111', 'ba222222-2222-2222-2222-222222222222',
  'ba333333-3333-3333-3333-333333333333', 'ba444444-4444-4444-4444-444444444444',
  'ba555555-5555-5555-5555-555555555555', 'ba666666-6666-6666-6666-666666666666',
  'ba777777-7777-7777-7777-777777777777', 'ba888888-8888-8888-8888-888888888888',
  'ba999999-9999-9999-9999-999999999999', 'baaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
  'babbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');
delete from public.admin_activity_logs
 where target_type = 'payment' and target_id in (
  'ba111111-1111-1111-1111-111111111111', 'ba222222-2222-2222-2222-222222222222',
  'ba333333-3333-3333-3333-333333333333', 'ba444444-4444-4444-4444-444444444444',
  'ba555555-5555-5555-5555-555555555555', 'ba666666-6666-6666-6666-666666666666',
  'ba777777-7777-7777-7777-777777777777', 'ba888888-8888-8888-8888-888888888888',
  'ba999999-9999-9999-9999-999999999999', 'baaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
  'babbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');
delete from public.notifications where booking_id in (
  'b9999991-9999-9999-9999-999999999991', 'b9999992-9992-9992-9992-999999999992',
  'b9999993-9993-9993-9993-999999999993', 'b9999994-9994-9994-9994-999999999994',
  'b9999995-9995-9995-9995-999999999995', 'b9999996-9996-9996-9996-999999999996');
delete from public.payments where id = 'ba888888-8888-8888-8888-888888888888';
update public.payments
   set status = 'unpaid', paid_at = null, confirmed_by = null
 where id in (
  'ba111111-1111-1111-1111-111111111111', 'ba222222-2222-2222-2222-222222222222',
  'ba333333-3333-3333-3333-333333333333', 'ba444444-4444-4444-4444-444444444444',
  'ba555555-5555-5555-5555-555555555555', 'ba666666-6666-6666-6666-666666666666',
  'ba777777-7777-7777-7777-777777777777',
  'ba999999-9999-9999-9999-999999999999', 'baaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
  'babbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb');

-- GUC konteks PostgREST service_role untuk semua pemanggilan confirm
-- (kecuali R-CFM-03/04/12 yang memang menguji tanpa/dengan peran lain).
select set_config('request.jwt.claims', '{"role":"service_role"}', false);

-- ============================================================================
-- R-CFM-00: fungsi ada, SECURITY DEFINER milik postgres, search_path='',
--   GRANT hanya service_role (anon + authenticated tidak punya EXECUTE).
-- ============================================================================
do $$
declare
  v_definer boolean;
  v_search_path text;
  v_owner text;
  v_svc boolean;
  v_auth boolean;
  v_anon boolean;
begin
  select p.prosecdef, p.proconfig::text, r.rolname
    into v_definer, v_search_path, v_owner
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    join pg_roles r on r.oid = p.proowner
   where n.nspname = 'public'
     and p.proname = 'confirm_manual_payment'
     and p.pronargs = 2;
  v_svc := has_function_privilege('service_role', 'public.confirm_manual_payment(uuid, uuid)', 'execute');
  v_auth := has_function_privilege('authenticated', 'public.confirm_manual_payment(uuid, uuid)', 'execute');
  v_anon := has_function_privilege('anon', 'public.confirm_manual_payment(uuid, uuid)', 'execute');
  if v_definer and v_owner = 'postgres' and v_search_path like '%search_path=%'
     and v_svc and not v_auth and not v_anon then
    insert into public._uji_cfm_results values ('R-CFM-00', 'LOLOS',
      format('definer=%s owner=%s search_path=%s grant: svc=%s auth=%s anon=%s', v_definer, v_owner, v_search_path, v_svc, v_auth, v_anon));
    raise notice 'R-CFM-00 definisi + GRANT: LOLOS';
  else
    insert into public._uji_cfm_results values ('R-CFM-00', 'GAGAL',
      format('definer=%s owner=%s search_path=%s grant: svc=%s auth=%s anon=%s', v_definer, v_owner, v_search_path, v_svc, v_auth, v_anon));
    raise notice 'R-CFM-00 definisi + GRANT: GAGAL';
  end if;
end $$;

-- ============================================================================
-- R-CFM-01: confirm sukses ATOMIK (P1): status paid + paid_at +
--   confirmed_by + tepat 1 event 'paid' (raw_payload proof_verified +
--   proof path) + 1 admin_activity_logs + 1 notifications.
-- ============================================================================
do $$
declare
  v_r jsonb;
  v_status text;
  v_paid_at timestamptz;
  v_confirmed_by uuid;
  v_ev int;
  v_log int;
  v_notif int;
  v_proof_ok boolean;
begin
  select public.confirm_manual_payment(
    'ba111111-1111-1111-1111-111111111111',
    'b1111111-1111-1111-1111-111111111111') into v_r;
  select status, paid_at, confirmed_by into v_status, v_paid_at, v_confirmed_by
    from public.payments where id = 'ba111111-1111-1111-1111-111111111111';
  select count(*) into v_ev from public.payment_events
   where payment_id = 'ba111111-1111-1111-1111-111111111111' and event_type = 'paid';
  select count(*) into v_log from public.admin_activity_logs
   where target_type = 'payment' and target_id = 'ba111111-1111-1111-1111-111111111111'
     and action = 'confirm_manual_payment';
  select count(*) into v_notif from public.notifications
   where booking_id = 'b9999991-9999-9999-9999-999999999991' and type = 'payment';
  select (raw_payload->>'proof_verified')::boolean is true
     and raw_payload->>'proof_storage_path' = 'b2222222-2222-2222-2222-222222222222/b9999991-9999-9999-9999-999999999991.jpg'
     and raw_payload->>'proof_bucket' = 'payment_proofs'
     and raw_payload->>'proof_owner_id' = 'b2222222-2222-2222-2222-222222222222'
    into v_proof_ok
    from public.payment_events
   where payment_id = 'ba111111-1111-1111-1111-111111111111' and event_type = 'paid';
  if (v_r->>'confirmed')::boolean is true
     and v_status = 'paid' and v_paid_at is not null
     and v_confirmed_by = 'b1111111-1111-1111-1111-111111111111'
     and (v_r->'payment'->>'status') = 'paid'
     and v_ev = 1 and v_log = 1 and v_notif = 1 and v_proof_ok then
    insert into public._uji_cfm_results values ('R-CFM-01', 'LOLOS',
      'confirm atomik: paid + paid_at + confirmed_by + 1 event + 1 log + 1 notif, payload proof benar');
    raise notice 'R-CFM-01 confirm sukses atomik: LOLOS';
  else
    insert into public._uji_cfm_results values ('R-CFM-01', 'GAGAL',
      format('rpc=%s status=%s paid_at=%s confirmed_by=%s ev=%s log=%s notif=%s proof_ok=%s',
        v_r::text, v_status, v_paid_at, v_confirmed_by, v_ev, v_log, v_notif, v_proof_ok));
    raise notice 'R-CFM-01 confirm sukses atomik: GAGAL';
  end if;
end $$;

-- ============================================================================
-- R-CFM-02: RPC berhasil untuk service_role (kontrol positif GRANT).
-- ============================================================================
\echo '--- R-CFM-02: RPC sebagai service_role -> HARUS BERHASIL ---'
set session authorization service_role;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
do $$
declare
  v_r jsonb;
begin
  select public.confirm_manual_payment(
    'ba222222-2222-2222-2222-222222222222',
    'b1111111-1111-1111-1111-111111111111') into v_r;
  if (v_r->>'confirmed')::boolean is true then
    insert into public._uji_cfm_results values ('R-CFM-02', 'LOLOS', 'service_role confirmed=true: ' || v_r::text);
    raise notice 'R-CFM-02 service_role: LOLOS';
  else
    insert into public._uji_cfm_results values ('R-CFM-02', 'GAGAL', 'hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-CFM-02 service_role: GAGAL (%s)', coalesce(v_r::text, 'NULL');
  end if;
exception when others then
  insert into public._uji_cfm_results values ('R-CFM-02', 'GAGAL', 'error: ' || left(sqlerrm, 120));
  raise notice 'R-CFM-02 service_role: GAGAL (error: %)', left(sqlerrm, 120);
end $$;
reset session authorization;
select set_config('request.jwt.claims', '{"role":"service_role"}', false);

-- ============================================================================
-- R-CFM-03: RPC ditolak untuk authenticated (42501 permission denied
--   for function) — GRANT hanya service_role.
-- ============================================================================
\echo '--- R-CFM-03: RPC sebagai authenticated -> HARUS DITOLAK ---'
set session authorization authenticated;
select set_config('sewaan.test_uid', 'b2222222-2222-2222-2222-222222222222', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_r jsonb;
begin
  begin
    select public.confirm_manual_payment(
      'ba666666-6666-6666-6666-666666666666',
      'b1111111-1111-1111-1111-111111111111') into v_r;
    insert into public._uji_cfm_results values ('R-CFM-03', 'GAGAL', 'RPC oleh authenticated TIDAK ditolak, hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-CFM-03 authenticated: GAGAL (tidak ditolak!)';
  exception when insufficient_privilege then
    if sqlerrm like '%permission denied for function%' then
      insert into public._uji_cfm_results values ('R-CFM-03', 'LOLOS', 'ditolak GRANT: ' || left(sqlerrm, 100));
      raise notice 'R-CFM-03 authenticated: LOLOS (ditolak GRANT)';
    else
      insert into public._uji_cfm_results values ('R-CFM-03', 'GAGAL', 'ditolak tapi bukan GRANT fungsi: ' || left(sqlerrm, 100));
      raise notice 'R-CFM-03 authenticated: GAGAL (ditolak bukan oleh GRANT: %)', left(sqlerrm, 100);
    end if;
  end;
end $$;
reset session authorization;
select set_config('request.jwt.claims', '{"role":"service_role"}', false);

-- ============================================================================
-- R-CFM-04: RPC ditolak untuk anon (42501 permission denied for function).
-- ============================================================================
\echo '--- R-CFM-04: RPC sebagai anon -> HARUS DITOLAK ---'
set session authorization anon;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"anon"}', false);
do $$
declare
  v_r jsonb;
begin
  begin
    select public.confirm_manual_payment(
      'ba666666-6666-6666-6666-666666666666',
      'b1111111-1111-1111-1111-111111111111') into v_r;
    insert into public._uji_cfm_results values ('R-CFM-04', 'GAGAL', 'RPC oleh anon TIDAK ditolak, hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-CFM-04 anon: GAGAL (tidak ditolak!)';
  exception when insufficient_privilege then
    if sqlerrm like '%permission denied for function%' then
      insert into public._uji_cfm_results values ('R-CFM-04', 'LOLOS', 'ditolak GRANT: ' || left(sqlerrm, 100));
      raise notice 'R-CFM-04 anon: LOLOS (ditolak GRANT)';
    else
      insert into public._uji_cfm_results values ('R-CFM-04', 'GAGAL', 'ditolak tapi bukan GRANT fungsi: ' || left(sqlerrm, 100));
      raise notice 'R-CFM-04 anon: GAGAL (ditolak bukan oleh GRANT: %)', left(sqlerrm, 100);
    end if;
  end;
end $$;
reset session authorization;
select set_config('request.jwt.claims', '{"role":"service_role"}', false);

-- ============================================================================
-- R-CFM-05: p_admin_id bukan admin (customer C1) -> NOT_ADMIN, tidak ada
--   perubahan apa pun (status tetap unpaid, 0 event/log/notif).
-- ============================================================================
do $$
declare
  v_r jsonb;
  v_status text;
  v_ev int;
  v_log int;
begin
  select public.confirm_manual_payment(
    'ba666666-6666-6666-6666-666666666666',
    'b2222222-2222-2222-2222-222222222222') into v_r;
  select status into v_status from public.payments where id = 'ba666666-6666-6666-6666-666666666666';
  select count(*) into v_ev from public.payment_events where payment_id = 'ba666666-6666-6666-6666-666666666666';
  select count(*) into v_log from public.admin_activity_logs where target_type = 'payment' and target_id = 'ba666666-6666-6666-6666-666666666666';
  if (v_r->>'confirmed')::boolean is false and v_r->>'reason' = 'NOT_ADMIN'
     and v_status = 'unpaid' and v_ev = 0 and v_log = 0 then
    insert into public._uji_cfm_results values ('R-CFM-05', 'LOLOS', 'bukan admin -> NOT_ADMIN, tanpa perubahan: ' || v_r::text);
    raise notice 'R-CFM-05 bukan admin: LOLOS';
  else
    insert into public._uji_cfm_results values ('R-CFM-05', 'GAGAL',
      format('rpc=%s status=%s ev=%s log=%s', v_r::text, v_status, v_ev, v_log));
    raise notice 'R-CFM-05 bukan admin: GAGAL';
  end if;
end $$;

-- ============================================================================
-- R-CFM-06: p_admin_id NULL -> NOT_ADMIN, tidak ada perubahan apa pun.
-- ============================================================================
do $$
declare
  v_r jsonb;
  v_status text;
  v_ev int;
begin
  select public.confirm_manual_payment(
    'ba777777-7777-7777-7777-777777777777', null) into v_r;
  select status into v_status from public.payments where id = 'ba777777-7777-7777-7777-777777777777';
  select count(*) into v_ev from public.payment_events where payment_id = 'ba777777-7777-7777-7777-777777777777';
  if (v_r->>'confirmed')::boolean is false and v_r->>'reason' = 'NOT_ADMIN'
     and v_status = 'unpaid' and v_ev = 0 then
    insert into public._uji_cfm_results values ('R-CFM-06', 'LOLOS', 'admin NULL -> NOT_ADMIN, tanpa perubahan: ' || v_r::text);
    raise notice 'R-CFM-06 admin NULL: LOLOS';
  else
    insert into public._uji_cfm_results values ('R-CFM-06', 'GAGAL',
      format('rpc=%s status=%s ev=%s', v_r::text, v_status, v_ev));
    raise notice 'R-CFM-06 admin NULL: GAGAL';
  end if;
end $$;

-- ============================================================================
-- R-CFM-07: payment sudah paid (confirm P11 dua kali sekuensial) ->
--   kedua PAYMENT_ALREADY_PROCESSED, event 'paid' TETAP SATU (tidak
--   ganda), log + notif tetap satu. (Konkurensi dua sesi bersamaan ada
--   di a-h1-concurrency.sh; di sini hanya sekuensial.)
-- ============================================================================
do $$
declare
  v_r1 jsonb;
  v_r2 jsonb;
  v_ev int;
  v_log int;
  v_notif int;
begin
  select public.confirm_manual_payment(
    'babbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
    'b1111111-1111-1111-1111-111111111111') into v_r1;
  select public.confirm_manual_payment(
    'babbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',
    'b1111111-1111-1111-1111-111111111111') into v_r2;
  select count(*) into v_ev from public.payment_events
   where payment_id = 'babbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb' and event_type = 'paid';
  select count(*) into v_log from public.admin_activity_logs
   where target_type = 'payment' and target_id = 'babbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'
     and action = 'confirm_manual_payment';
  select count(*) into v_notif from public.notifications
   where booking_id = 'b9999996-9996-9996-9996-999999999996' and type = 'payment'
     and user_id = 'b2222222-2222-2222-2222-222222222222';
  if (v_r1->>'confirmed')::boolean is true
     and (v_r2->>'confirmed')::boolean is false
     and v_r2->>'reason' = 'PAYMENT_ALREADY_PROCESSED'
     and v_ev = 1 and v_log = 1 and v_notif = 1 then
    insert into public._uji_cfm_results values ('R-CFM-07', 'LOLOS',
      'confirm kedua ditolak PAYMENT_ALREADY_PROCESSED, event/log/notif tetap 1');
    raise notice 'R-CFM-07 sudah paid: LOLOS';
  else
    insert into public._uji_cfm_results values ('R-CFM-07', 'GAGAL',
      format('rpc1=%s rpc2=%s ev=%s log=%s notif=%s', v_r1::text, v_r2::text, v_ev, v_log, v_notif));
    raise notice 'R-CFM-07 sudah paid: GAGAL';
  end if;
end $$;

-- ============================================================================
-- R-CFM-08: file bukti tidak ditemukan (P3, tanpa objek) ->
--   PROOF_NOT_FOUND, status tetap unpaid, TIDAK ada event 'paid'.
-- ============================================================================
do $$
declare
  v_r jsonb;
  v_status text;
  v_ev int;
begin
  select public.confirm_manual_payment(
    'ba333333-3333-3333-3333-333333333333',
    'b1111111-1111-1111-1111-111111111111') into v_r;
  select status into v_status from public.payments where id = 'ba333333-3333-3333-3333-333333333333';
  select count(*) into v_ev from public.payment_events
   where payment_id = 'ba333333-3333-3333-3333-333333333333' and event_type = 'paid';
  if (v_r->>'confirmed')::boolean is false and v_r->>'reason' = 'PROOF_NOT_FOUND'
     and v_status = 'unpaid' and v_ev = 0 then
    insert into public._uji_cfm_results values ('R-CFM-08', 'LOLOS', 'file hilang -> PROOF_NOT_FOUND, tanpa perubahan: ' || v_r::text);
    raise notice 'R-CFM-08 file tidak ditemukan: LOLOS';
  else
    insert into public._uji_cfm_results values ('R-CFM-08', 'GAGAL',
      format('rpc=%s status=%s ev=%s', v_r::text, v_status, v_ev));
    raise notice 'R-CFM-08 file tidak ditemukan: GAGAL';
  end if;
end $$;

-- ============================================================================
-- R-CFM-09: pemilik file salah (P4, owner_id = C2) ->
--   PROOF_OWNER_MISMATCH, status tetap unpaid, TIDAK ada event 'paid'.
-- ============================================================================
do $$
declare
  v_r jsonb;
  v_status text;
  v_ev int;
begin
  select public.confirm_manual_payment(
    'ba444444-4444-4444-4444-444444444444',
    'b1111111-1111-1111-1111-111111111111') into v_r;
  select status into v_status from public.payments where id = 'ba444444-4444-4444-4444-444444444444';
  select count(*) into v_ev from public.payment_events
   where payment_id = 'ba444444-4444-4444-4444-444444444444' and event_type = 'paid';
  if (v_r->>'confirmed')::boolean is false and v_r->>'reason' = 'PROOF_OWNER_MISMATCH'
     and v_status = 'unpaid' and v_ev = 0 then
    insert into public._uji_cfm_results values ('R-CFM-09', 'LOLOS', 'owner salah -> PROOF_OWNER_MISMATCH, tanpa perubahan: ' || v_r::text);
    raise notice 'R-CFM-09 owner salah: LOLOS';
  else
    insert into public._uji_cfm_results values ('R-CFM-09', 'GAGAL',
      format('rpc=%s status=%s ev=%s', v_r::text, v_status, v_ev));
    raise notice 'R-CFM-09 owner salah: GAGAL';
  end if;
end $$;

-- ============================================================================
-- R-CFM-10: path bukti salah (P5, ekstensi .exe) -> PROOF_PATH_INVALID,
--   status tetap unpaid, TIDAK ada event 'paid'.
-- ============================================================================
do $$
declare
  v_r jsonb;
  v_status text;
  v_ev int;
begin
  select public.confirm_manual_payment(
    'ba555555-5555-5555-5555-555555555555',
    'b1111111-1111-1111-1111-111111111111') into v_r;
  select status into v_status from public.payments where id = 'ba555555-5555-5555-5555-555555555555';
  select count(*) into v_ev from public.payment_events
   where payment_id = 'ba555555-5555-5555-5555-555555555555' and event_type = 'paid';
  if (v_r->>'confirmed')::boolean is false and v_r->>'reason' = 'PROOF_PATH_INVALID'
     and v_status = 'unpaid' and v_ev = 0 then
    insert into public._uji_cfm_results values ('R-CFM-10', 'LOLOS', 'path salah -> PROOF_PATH_INVALID, tanpa perubahan: ' || v_r::text);
    raise notice 'R-CFM-10 path salah: LOLOS';
  else
    insert into public._uji_cfm_results values ('R-CFM-10', 'GAGAL',
      format('rpc=%s status=%s ev=%s', v_r::text, v_status, v_ev));
    raise notice 'R-CFM-10 path salah: GAGAL';
  end if;
end $$;

-- ============================================================================
-- R-CFM-11: booking menggantung (payment P8 dibuat dengan booking_id
--   yang tidak ada di bookings) -> BOOKING_MISMATCH, tanpa perubahan.
--   Keadaan ini MUSTAHIL lewat API (FK RESTRICT) — dibuat di sini
--   sebagai superuser dengan session_replication_role = 'replica'
--   (hanya di transaksi DO ini) untuk membuktikan cabang passthrough
--   reason dari verify_payment_proof. Baris P8 dihapus lagi di akhir
--   blok agar tidak meninggalkan FK menggantung di DB uji.
-- ============================================================================
do $$
declare
  v_r jsonb;
  v_status text;
  v_ev int;
begin
  set local session_replication_role = 'replica';
  insert into public.payments
    (id, booking_id, method, status, amount, gateway, idempotency_key, proof_storage_path)
  values ('ba888888-8888-8888-8888-888888888888',
    'b0000000-0000-0000-0000-000000000000', 'bank_transfer', 'unpaid', 100000, 'manual', 'cfm-pay-8',
    'b2222222-2222-2222-2222-222222222222/b0000000-0000-0000-0000-000000000000.png');
  -- Kembalikan peran replikasi agar pemanggilan confirm di bawah berjalan
  -- dengan trigger/guard normal (hanya INSERT di atas yang butuh bypass FK).
  set local session_replication_role = 'origin';
  select public.confirm_manual_payment(
    'ba888888-8888-8888-8888-888888888888',
    'b1111111-1111-1111-1111-111111111111') into v_r;
  select status into v_status from public.payments where id = 'ba888888-8888-8888-8888-888888888888';
  select count(*) into v_ev from public.payment_events
   where payment_id = 'ba888888-8888-8888-8888-888888888888' and event_type = 'paid';
  delete from public.payments where id = 'ba888888-8888-8888-8888-888888888888';
  if (v_r->>'confirmed')::boolean is false and v_r->>'reason' = 'BOOKING_MISMATCH'
     and v_status = 'unpaid' and v_ev = 0 then
    insert into public._uji_cfm_results values ('R-CFM-11', 'LOLOS', 'booking menggantung -> BOOKING_MISMATCH, tanpa perubahan: ' || v_r::text);
    raise notice 'R-CFM-11 booking mismatch: LOLOS';
  else
    insert into public._uji_cfm_results values ('R-CFM-11', 'GAGAL',
      format('rpc=%s status=%s ev=%s', v_r::text, v_status, v_ev));
    raise notice 'R-CFM-11 booking mismatch: GAGAL';
  end if;
end $$;

-- ============================================================================
-- R-CFM-12: TANPA GUC request.jwt.claims service_role, guard
--   guard_payments_proof_update MENOLAK UPDATE di dalam RPC (fail-closed):
--   RPC me-RAISE, status tetap unpaid, TIDAK ada event 'paid'.
--   Ini membuktikan ketergantungan RPC pada konteks PostgREST — dan
--   bahwa guard tetap berlaku di dalam RPC (bukan bypass diam-diam).
-- ============================================================================
\echo '--- R-CFM-12: RPC tanpa klaim service_role -> HARUS DITOLAK GUARD ---'
select set_config('request.jwt.claims', '', false);
do $$
declare
  v_r jsonb;
  v_status text;
  v_ev int;
begin
  begin
    select public.confirm_manual_payment(
      'ba999999-9999-9999-9999-999999999999',
      'b1111111-1111-1111-1111-111111111111') into v_r;
    insert into public._uji_cfm_results values ('R-CFM-12', 'GAGAL', 'RPC tanpa klaim TIDAK ditolak guard, hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-CFM-12 tanpa klaim: GAGAL (tidak ditolak!)';
  exception when others then
    select status into v_status from public.payments where id = 'ba999999-9999-9999-9999-999999999999';
    select count(*) into v_ev from public.payment_events
     where payment_id = 'ba999999-9999-9999-9999-999999999999' and event_type = 'paid';
    if sqlerrm like '%hanya boleh mengubah bukti transfer%'
       and v_status = 'unpaid' and v_ev = 0 then
      insert into public._uji_cfm_results values ('R-CFM-12', 'LOLOS', 'guard menolak tanpa klaim: ' || left(sqlerrm, 100));
      raise notice 'R-CFM-12 tanpa klaim: LOLOS (ditolak guard)';
    else
      insert into public._uji_cfm_results values ('R-CFM-12', 'GAGAL',
        format('error=%s status=%s ev=%s', left(sqlerrm, 120), v_status, v_ev));
      raise notice 'R-CFM-12 tanpa klaim: GAGAL (error lain: %)', left(sqlerrm, 120);
    end if;
  end;
end $$;
-- Kembalikan konteks PostgREST untuk uji berikutnya.
select set_config('request.jwt.claims', '{"role":"service_role"}', false);

-- ============================================================================
-- R-CFM-13: payment tidak ada -> PAYMENT_NOT_FOUND.
-- ============================================================================
do $$
declare
  v_r jsonb;
begin
  select public.confirm_manual_payment(
    'b0000001-0000-4000-8000-000000000001',
    'b1111111-1111-1111-1111-111111111111') into v_r;
  if (v_r->>'confirmed')::boolean is false and v_r->>'reason' = 'PAYMENT_NOT_FOUND' then
    insert into public._uji_cfm_results values ('R-CFM-13', 'LOLOS', 'payment tidak ada -> PAYMENT_NOT_FOUND: ' || v_r::text);
    raise notice 'R-CFM-13 payment tidak ada: LOLOS';
  else
    insert into public._uji_cfm_results values ('R-CFM-13', 'GAGAL', 'hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-CFM-13 payment tidak ada: GAGAL (%s)', coalesce(v_r::text, 'NULL');
  end if;
end $$;

-- ============================================================================
-- R-CFM-14: amount tidak cocok (P10: 50000 vs total 100000) ->
--   AMOUNT_MISMATCH, status tetap unpaid, TIDAK ada event 'paid'.
-- ============================================================================
do $$
declare
  v_r jsonb;
  v_status text;
  v_ev int;
begin
  select public.confirm_manual_payment(
    'baaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',
    'b1111111-1111-1111-1111-111111111111') into v_r;
  select status into v_status from public.payments where id = 'baaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
  select count(*) into v_ev from public.payment_events
   where payment_id = 'baaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' and event_type = 'paid';
  if (v_r->>'confirmed')::boolean is false and v_r->>'reason' = 'AMOUNT_MISMATCH'
     and v_status = 'unpaid' and v_ev = 0 then
    insert into public._uji_cfm_results values ('R-CFM-14', 'LOLOS', 'amount salah -> AMOUNT_MISMATCH, tanpa perubahan: ' || v_r::text);
    raise notice 'R-CFM-14 amount tidak cocok: LOLOS';
  else
    insert into public._uji_cfm_results values ('R-CFM-14', 'GAGAL',
      format('rpc=%s status=%s ev=%s', v_r::text, v_status, v_ev));
    raise notice 'R-CFM-14 amount tidak cocok: GAGAL';
  end if;
end $$;

-- Bersihkan GUC identitas simulasi agar file uji berikutnya mulai bersih.
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
select set_config('sewaan.internal_update', 'false', false);

-- Ringkasan + GERBANG (G): gagalkan file ini bila ada satu pun GAGAL.
select test_id, hasil, detail from public._uji_cfm_results order by test_id;
select 'UJI CONFIRM LOLOS: ' || count(*) from public._uji_cfm_results where hasil = 'LOLOS';
select 'UJI CONFIRM GAGAL: ' || count(*) from public._uji_cfm_results where hasil = 'GAGAL';
do $$
begin
  if exists (select 1 from public._uji_cfm_results where hasil = 'GAGAL') then
    raise exception 'SEWAAN: ada uji RPC confirm_manual_payment GAGAL (lihat public._uji_cfm_results) — suite DIHENTIKAN';
  end if;
end $$;
