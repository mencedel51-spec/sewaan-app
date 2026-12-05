-- ============================================================================
-- SEWAAN — Uji RPC verify_payment_proof (0008 §15, P0) — lokal, PostgreSQL 16.
-- Dijalankan SETELAH migrasi 0001-0008 (+ seed) dalam SATU sesi psql
-- sebagai superuser postgres. WIRING RUNNER (diusulkan, belum dipasang —
-- run_local_tests.sh milik pekerja lain): tambahkan sebagai langkah 10,
-- setelah uji concurrency (langkah 9):
--   echo "== 10. Uji RPC verify_payment_proof =="
--   $PSQL -d "$DB" -f "$APP_DIR/supabase/tests/test_rpc_verify_proof.sql" || exit 1
--   echo "== 10b. Gerbang: tidak boleh ada uji RPC GAGAL (G) =="
--   $PSQL -d "$DB" -t -A -c "select count(*) from public._uji_rpc_results where hasil = 'GAGAL';" | grep -qx '0' \
--     || { echo "GAGAL: ada uji RPC yang GAGAL (select * from public._uji_rpc_results where hasil = 'GAGAL')"; exit 1; }
--
-- SIMULASI PERAN (pola yang sama seperti test_security_0008.sql):
--  * SET SESSION AUTHORIZATION <peran> + GUC stub sewaan.test_uid
--    (= auth.uid()) dan request.jwt.claims (= klaim JWT).
--  * Setiap uji mencatat ID + LOLOS/GAGAL + detail ke
--    public._uji_rpc_results; ringkasan + GERBANG di akhir file (DO block
--    me-raise bila ada GAGAL, seperti test_functional.sql).
--  * Pernyataan yang HARUS gagal dibungkus DO ... EXCEPTION agar psql
--    (ON_ERROR_STOP=1) tidak menghentikan suite.
--
-- KETERBATASAN (baca sebelum menilai hasil):
--  * Ini membuktikan RPC SQL berjalan di Postgres LOKAL (PG16) + GRANT +
--    RLS stub — BUKAN bukti RPC berjalan di Cloud (butuh gerbang
--    S-D3-cloud + uji confirm end-to-end). Stub storage.objects mengisi
--    owner DAN owner_id (R-1 tetap UNVERIFIED untuk upload nyata).
--  * Uji reuse (R-RPC-06) butuh keadaan dua payment berbagi satu path —
--    keadaan yang dicegah index unik K12 DAN guard D3. File ini membuat
--    keadaan itu SEMENTARA di DB uji saja (lepas index + flag internal
--    sewaan.internal_update) dan memulihkan keduanya di semua jalur
--    keluar; DB uji dibuat ulang tiap jalan suite (run_local_tests.sh).
-- ============================================================================

drop table if exists public._uji_rpc_results;
create table public._uji_rpc_results (
  test_id text primary key,
  hasil text not null check (hasil in ('LOLOS', 'GAGAL')),
  detail text
);
grant select, insert, update, delete on public._uji_rpc_results
  to anon, authenticated, service_role;

-- ---------- Fixture uji RPC (UUID tetap, prefix c/d/e, tidak bentrok
--    dengan fixture test_security_0008.sql) ----------
insert into auth.users (id, email) values
  ('c1111111-1111-1111-1111-111111111111', 'rpc-pelanggan@contoh.id'),
  ('c2222222-2222-2222-2222-222222222222', 'rpc-pelanggan-lain@contoh.id'),
  ('c3333333-3333-3333-3333-333333333333', 'rpc-mitra@contoh.id')
on conflict (id) do nothing;

insert into public.users (id, role, full_name) values
  ('c1111111-1111-1111-1111-111111111111', 'customer', 'RPC Pelanggan'),
  ('c2222222-2222-2222-2222-222222222222', 'customer', 'RPC Pelanggan Lain'),
  ('c3333333-3333-3333-3333-333333333333', 'partner', 'RPC Mitra')
on conflict (id) do nothing;

insert into public.categories (id, name, slug) values
  ('f1111111-1111-1111-1111-111111111111', 'RPC Uji', 'rpc-uji')
on conflict (id) do nothing;

insert into public.services (id, category_id, name, slug, base_price) values
  ('f2222222-2222-2222-2222-222222222222', 'f1111111-1111-1111-1111-111111111111', 'RPC Layanan Uji', 'rpc-layanan-uji', 100000)
on conflict (id) do nothing;

insert into public.partner_profiles (id, user_id, display_name, verification_status, is_online, base_lat, base_lng)
values ('a1111111-1111-1111-1111-111111111111', 'c3333333-3333-3333-3333-333333333333', 'RPC Mitra', 'pending', true, -6.2000, 106.8000)
on conflict (id) do nothing;

insert into public.partner_services (id, partner_id, service_id, price)
values ('a2222222-2222-2222-2222-222222222222', 'a1111111-1111-1111-1111-111111111111', 'f2222222-2222-2222-2222-222222222222', 100000)
on conflict (id) do nothing;

-- Booking B1..B5 (semua milik C1, harga 100000 — sesuai guard harga §8).
insert into public.bookings
  (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
   service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
select v.id, 'c1111111-1111-1111-1111-111111111111',
  'a1111111-1111-1111-1111-111111111111', 'a2222222-2222-2222-2222-222222222222',
  'Jl. Uji RPC No. 1', now() + interval '2 hours',
  100000, 0, 100000, 0, 100000, 'bank_transfer'
from (values
  ('d1111111-1111-1111-1111-111111111111'::uuid),
  ('d2222222-2222-2222-2222-222222222222'::uuid),
  ('d3333333-3333-3333-3333-333333333333'::uuid),
  ('d4444444-4444-4444-4444-444444444444'::uuid),
  ('d5555555-5555-5555-5555-555555555555'::uuid)
) as v(id)
on conflict (id) do nothing;

-- Payment fixture (PM1..PM8 — lihat komentar tiap baris).
insert into public.payments
  (id, booking_id, method, status, amount, gateway, idempotency_key, proof_storage_path)
values
  ('e1111111-1111-1111-1111-111111111111', 'd1111111-1111-1111-1111-111111111111', 'bank_transfer', 'unpaid', 100000, 'manual', 'rpc-pay-1', 'c1111111-1111-1111-1111-111111111111/d1111111-1111-1111-1111-111111111111.jpg'),
  ('e2222222-2222-2222-2222-222222222222', 'd2222222-2222-2222-2222-222222222222', 'bank_transfer', 'unpaid', 100000, 'manual', 'rpc-pay-2', 'c1111111-1111-1111-1111-111111111111/d2222222-2222-2222-2222-222222222222.jpg'),
  ('e3333333-3333-3333-3333-333333333333', 'd1111111-1111-1111-1111-111111111111', 'bank_transfer', 'unpaid', 50000, 'manual', 'rpc-pay-3', 'c1111111-1111-1111-1111-111111111111/d1111111-1111-1111-1111-111111111111.png'),
  ('e4444444-4444-4444-4444-444444444444', 'd3333333-3333-3333-3333-333333333333', 'bank_transfer', 'unpaid', 100000, 'manual', 'rpc-pay-4', 'c1111111-1111-1111-1111-111111111111/d3333333-3333-3333-3333-333333333333.jpg'),
  ('e5555555-5555-5555-5555-555555555555', 'd4444444-4444-4444-4444-444444444444', 'bank_transfer', 'unpaid', 100000, 'manual', 'rpc-pay-5', 'c1111111-1111-1111-1111-111111111111/d4444444-4444-4444-4444-444444444444.exe'),
  ('e6666666-6666-6666-6666-666666666666', 'd4444444-4444-4444-4444-444444444444', 'bank_transfer', 'unpaid', 100000, 'manual', 'rpc-pay-6', 'c1111111-1111-1111-1111-111111111111/../d4444444-4444-4444-4444-444444444444.jpg'),
  ('e7777777-7777-7777-7777-777777777777', 'd4444444-4444-4444-4444-444444444444', 'bank_transfer', 'unpaid', 100000, 'manual', 'rpc-pay-7', 'c1111111-1111-1111-1111-111111111111/d4444444-4444-4444-4444-444444444444.jpg'),
  ('e8888888-8888-8888-8888-888888888888', 'd5555555-5555-5555-5555-555555555555', 'bank_transfer', 'unpaid', 100000, 'manual', 'rpc-pay-8', 'c1111111-1111-1111-1111-111111111111/d5555555-5555-5555-5555-555555555555.jpg')
on conflict (id) do nothing;

-- File storage fixture (owner DAN owner_id diisi, seperti test_security).
-- PM1: valid. PM2: valid (booking lain). PM3: valid tapi amount salah.
-- PM4: HANYA di bucket avatars (bucket salah). PM5/PM6: tanpa objek (path
--   sudah ditolak di langkah format). PM7: tanpa objek (tidak ditemukan).
-- PM8: owner_id = C2 (pemilik salah).
-- Idempotensi: stub storage.objects TIDAK punya unique constraint
-- (bucket_id, name), jadi ON CONFLICT tidak mendeduplikasi — pakai
-- WHERE NOT EXISTS agar jalan ulang file tidak menggandakan baris
-- (R-RPC-12 menghitung baris pemilik).
insert into storage.objects (bucket_id, name, owner, owner_id)
select v.bucket_id, v.name, v.owner, v.owner_id
from (values
  ('payment_proofs', 'c1111111-1111-1111-1111-111111111111/d1111111-1111-1111-1111-111111111111.jpg',
   'c1111111-1111-1111-1111-111111111111'::uuid, 'c1111111-1111-1111-1111-111111111111'),
  ('payment_proofs', 'c1111111-1111-1111-1111-111111111111/d2222222-2222-2222-2222-222222222222.jpg',
   'c1111111-1111-1111-1111-111111111111'::uuid, 'c1111111-1111-1111-1111-111111111111'),
  ('payment_proofs', 'c1111111-1111-1111-1111-111111111111/d1111111-1111-1111-1111-111111111111.png',
   'c1111111-1111-1111-1111-111111111111'::uuid, 'c1111111-1111-1111-1111-111111111111'),
  ('avatars', 'c1111111-1111-1111-1111-111111111111/d3333333-3333-3333-3333-333333333333.jpg',
   'c1111111-1111-1111-1111-111111111111'::uuid, 'c1111111-1111-1111-1111-111111111111'),
  ('payment_proofs', 'c1111111-1111-1111-1111-111111111111/d5555555-5555-5555-5555-555555555555.jpg',
   'c2222222-2222-2222-2222-222222222222'::uuid, 'c2222222-2222-2222-2222-222222222222')
) as v(bucket_id, name, owner, owner_id)
where not exists (
  select 1 from storage.objects o
   where o.bucket_id = v.bucket_id and o.name = v.name
);

-- ============================================================================
-- R-RPC-00: fungsi ada, SECURITY DEFINER milik postgres, search_path='',
--   GRANT hanya service_role (anon + authenticated tidak punya EXECUTE).
-- ============================================================================
do $$
declare
  v_definer boolean;
  v_search_path text;
  v_svc boolean;
  v_auth boolean;
  v_anon boolean;
begin
  select p.prosecdef, p.proconfig::text
    into v_definer, v_search_path
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname = 'verify_payment_proof'
     and p.pronargs = 3;
  v_svc := has_function_privilege('service_role', 'public.verify_payment_proof(uuid, uuid, uuid)', 'execute');
  v_auth := has_function_privilege('authenticated', 'public.verify_payment_proof(uuid, uuid, uuid)', 'execute');
  v_anon := has_function_privilege('anon', 'public.verify_payment_proof(uuid, uuid, uuid)', 'execute');
  if v_definer and v_search_path like '%search_path=%'
     and v_svc and not v_auth and not v_anon then
    insert into public._uji_rpc_results values ('R-RPC-00', 'LOLOS',
      format('definer=%s search_path=%s grant: svc=%s auth=%s anon=%s', v_definer, v_search_path, v_svc, v_auth, v_anon));
    raise notice 'R-RPC-00 definisi + GRANT: LOLOS';
  else
    insert into public._uji_rpc_results values ('R-RPC-00', 'GAGAL',
      format('definer=%s search_path=%s grant: svc=%s auth=%s anon=%s', v_definer, v_search_path, v_svc, v_auth, v_anon));
    raise notice 'R-RPC-00 definisi + GRANT: GAGAL';
  end if;
end $$;

-- ============================================================================
-- R-RPC-01: bukti valid -> {"verified": true}, HANYA kunci itu.
-- ============================================================================
do $$
declare
  v_r jsonb;
begin
  select public.verify_payment_proof(
    'e1111111-1111-1111-1111-111111111111',
    'd1111111-1111-1111-1111-111111111111',
    'c1111111-1111-1111-1111-111111111111') into v_r;
  if (v_r->>'verified')::boolean is true
     and (select count(*) from jsonb_object_keys(v_r)) = 1 then
    insert into public._uji_rpc_results values ('R-RPC-01', 'LOLOS', 'verified=true, return minimal (1 kunci): ' || v_r::text);
    raise notice 'R-RPC-01 bukti valid: LOLOS';
  else
    insert into public._uji_rpc_results values ('R-RPC-01', 'GAGAL', 'hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-RPC-01 bukti valid: GAGAL (%s)', coalesce(v_r::text, 'NULL');
  end if;
end $$;

-- ============================================================================
-- R-RPC-02: file hanya ada di bucket lain -> PROOF_BUCKET_INVALID.
-- ============================================================================
do $$
declare
  v_r jsonb;
begin
  select public.verify_payment_proof(
    'e4444444-4444-4444-4444-444444444444',
    'd3333333-3333-3333-3333-333333333333',
    'c1111111-1111-1111-1111-111111111111') into v_r;
  if (v_r->>'verified')::boolean is false and v_r->>'reason' = 'PROOF_BUCKET_INVALID' then
    insert into public._uji_rpc_results values ('R-RPC-02', 'LOLOS', 'bucket salah: ' || v_r::text);
    raise notice 'R-RPC-02 bucket salah: LOLOS';
  else
    insert into public._uji_rpc_results values ('R-RPC-02', 'GAGAL', 'hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-RPC-02 bucket salah: GAGAL (%s)', coalesce(v_r::text, 'NULL');
  end if;
end $$;

-- ============================================================================
-- R-RPC-03: path salah -> PROOF_PATH_INVALID (ekstensi .exe + traversal).
-- ============================================================================
do $$
declare
  v_r1 jsonb;
  v_r2 jsonb;
begin
  select public.verify_payment_proof(
    'e5555555-5555-5555-5555-555555555555',
    'd4444444-4444-4444-4444-444444444444',
    'c1111111-1111-1111-1111-111111111111') into v_r1;
  select public.verify_payment_proof(
    'e6666666-6666-6666-6666-666666666666',
    'd4444444-4444-4444-4444-444444444444',
    'c1111111-1111-1111-1111-111111111111') into v_r2;
  if (v_r1->>'verified')::boolean is false and v_r1->>'reason' = 'PROOF_PATH_INVALID'
     and (v_r2->>'verified')::boolean is false and v_r2->>'reason' = 'PROOF_PATH_INVALID' then
    insert into public._uji_rpc_results values ('R-RPC-03', 'LOLOS', 'ext .exe + traversal -> PROOF_PATH_INVALID');
    raise notice 'R-RPC-03 path salah: LOLOS';
  else
    insert into public._uji_rpc_results values ('R-RPC-03', 'GAGAL', 'hasil: ' || coalesce(v_r1::text, 'NULL') || ' / ' || coalesce(v_r2::text, 'NULL'));
    raise notice 'R-RPC-03 path salah: GAGAL';
  end if;
end $$;

-- ============================================================================
-- R-RPC-04: file tidak ditemukan -> PROOF_NOT_FOUND.
-- ============================================================================
do $$
declare
  v_r jsonb;
begin
  select public.verify_payment_proof(
    'e7777777-7777-7777-7777-777777777777',
    'd4444444-4444-4444-4444-444444444444',
    'c1111111-1111-1111-1111-111111111111') into v_r;
  if (v_r->>'verified')::boolean is false and v_r->>'reason' = 'PROOF_NOT_FOUND' then
    insert into public._uji_rpc_results values ('R-RPC-04', 'LOLOS', 'file tidak ada: ' || v_r::text);
    raise notice 'R-RPC-04 file tidak ditemukan: LOLOS';
  else
    insert into public._uji_rpc_results values ('R-RPC-04', 'GAGAL', 'hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-RPC-04 file tidak ditemukan: GAGAL (%s)', coalesce(v_r::text, 'NULL');
  end if;
end $$;

-- ============================================================================
-- R-RPC-05: owner salah -> PROOF_OWNER_MISMATCH.
-- ============================================================================
do $$
declare
  v_r jsonb;
begin
  select public.verify_payment_proof(
    'e8888888-8888-8888-8888-888888888888',
    'd5555555-5555-5555-5555-555555555555',
    'c1111111-1111-1111-1111-111111111111') into v_r;
  if (v_r->>'verified')::boolean is false and v_r->>'reason' = 'PROOF_OWNER_MISMATCH' then
    insert into public._uji_rpc_results values ('R-RPC-05', 'LOLOS', 'owner salah: ' || v_r::text);
    raise notice 'R-RPC-05 owner salah: LOLOS';
  else
    insert into public._uji_rpc_results values ('R-RPC-05', 'GAGAL', 'hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-RPC-05 owner salah: GAGAL (%s)', coalesce(v_r::text, 'NULL');
  end if;
end $$;

-- ============================================================================
-- R-RPC-06: bukti sudah digunakan payment lain -> PROOF_ALREADY_USED.
--   Keadaan duplikat dicegah index unik K12 DAN guard D3, jadi file ini
--   membuatnya SEMENTARA (lepas index + flag internal) dan memulihkan
--   keduanya di semua jalur keluar. (a) dulu buktikan backstop K12:
--   INSERT payment kedua dengan path sama HARUS ditolak unique_violation.
-- ============================================================================
do $$
declare
  v_r jsonb;
  v_dup_rejected boolean := false;
  v_restored boolean := false;
begin
  -- (a) Backstop K12: duplikat INSERT ditolak.
  begin
    insert into public.payments
      (id, booking_id, method, status, amount, gateway, idempotency_key, proof_storage_path)
    values ('e9999999-9999-9999-9999-999999999999',
      'd2222222-2222-2222-2222-222222222222', 'bank_transfer', 'unpaid', 100000, 'manual', 'rpc-pay-dup',
      'c1111111-1111-1111-1111-111111111111/d1111111-1111-1111-1111-111111111111.jpg');
  exception when unique_violation then
    v_dup_rejected := true;
  end;
  if not v_dup_rejected then
    insert into public._uji_rpc_results values ('R-RPC-06', 'GAGAL', 'index K12 TIDAK menolak INSERT duplikat path');
    raise notice 'R-RPC-06 reuse: GAGAL (backstop K12 tidak menolak)';
    return;
  end if;

  -- (b) Cabang reuse RPC: PM3 (booking B1, seperti PM1) dipindah SEMENTARA
  --     ke path PM1. Flag internal melewati guard D3; index dilepas dulu.
  begin
    perform set_config('sewaan.internal_update', 'true', true);
    drop index if exists public.payments_proof_path_unique;
    update public.payments
       set proof_storage_path = 'c1111111-1111-1111-1111-111111111111/d1111111-1111-1111-1111-111111111111.jpg'
     where id = 'e3333333-3333-3333-3333-333333333333';
    select public.verify_payment_proof(
      'e1111111-1111-1111-1111-111111111111',
      'd1111111-1111-1111-1111-111111111111',
      'c1111111-1111-1111-1111-111111111111') into v_r;
    update public.payments
       set proof_storage_path = 'c1111111-1111-1111-1111-111111111111/d1111111-1111-1111-1111-111111111111.png'
     where id = 'e3333333-3333-3333-3333-333333333333';
    create unique index if not exists payments_proof_path_unique
      on public.payments (proof_storage_path) where proof_storage_path is not null;
    perform set_config('sewaan.internal_update', 'false', true);
    v_restored := true;
  exception when others then
    -- Pulihkan apa pun yang terjadi (path, index, flag), lalu GAGAL.
    begin
      update public.payments
         set proof_storage_path = 'c1111111-1111-1111-1111-111111111111/d1111111-1111-1111-1111-111111111111.png'
       where id = 'e3333333-3333-3333-3333-333333333333';
    exception when others then null;
    end;
    begin
      create unique index if not exists payments_proof_path_unique
        on public.payments (proof_storage_path) where proof_storage_path is not null;
    exception when others then null;
    end;
    begin
      perform set_config('sewaan.internal_update', 'false', true);
    exception when others then null;
    end;
    insert into public._uji_rpc_results values ('R-RPC-06', 'GAGAL', 'error saat uji cabang reuse: ' || left(sqlerrm, 120));
    raise notice 'R-RPC-06 reuse: GAGAL (error: %)', left(sqlerrm, 120);
    return;
  end;

  if not v_restored then
    insert into public._uji_rpc_results values ('R-RPC-06', 'GAGAL', 'pemulihan index/path tidak terjadi');
    raise notice 'R-RPC-06 reuse: GAGAL (tidak terpulihkan)';
  elsif (v_r->>'verified')::boolean is false and v_r->>'reason' = 'PROOF_ALREADY_USED' then
    insert into public._uji_rpc_results values ('R-RPC-06', 'LOLOS', 'duplikat ditolak K12 + RPC PROOF_ALREADY_USED, index+path dipulihkan');
    raise notice 'R-RPC-06 reuse: LOLOS';
  else
    insert into public._uji_rpc_results values ('R-RPC-06', 'GAGAL', 'hasil RPC: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-RPC-06 reuse: GAGAL (%s)', coalesce(v_r::text, 'NULL');
  end if;
end $$;

-- ============================================================================
-- R-RPC-07: booking tidak cocok -> BOOKING_MISMATCH (booking salah,
--   customer salah, payment tidak ada).
-- ============================================================================
do $$
declare
  v_r1 jsonb;
  v_r2 jsonb;
  v_r3 jsonb;
begin
  select public.verify_payment_proof(
    'e1111111-1111-1111-1111-111111111111',
    'd2222222-2222-2222-2222-222222222222',
    'c1111111-1111-1111-1111-111111111111') into v_r1;
  select public.verify_payment_proof(
    'e1111111-1111-1111-1111-111111111111',
    'd1111111-1111-1111-1111-111111111111',
    'c2222222-2222-2222-2222-222222222222') into v_r2;
  select public.verify_payment_proof(
    'e9999999-9999-9999-9999-999999999999',
    'd1111111-1111-1111-1111-111111111111',
    'c1111111-1111-1111-1111-111111111111') into v_r3;
  if (v_r1->>'reason' = 'BOOKING_MISMATCH')
     and (v_r2->>'reason' = 'BOOKING_MISMATCH')
     and (v_r3->>'reason' = 'BOOKING_MISMATCH') then
    insert into public._uji_rpc_results values ('R-RPC-07', 'LOLOS', 'booking salah + customer salah + payment tidak ada -> BOOKING_MISMATCH');
    raise notice 'R-RPC-07 booking tidak cocok: LOLOS';
  else
    insert into public._uji_rpc_results values ('R-RPC-07', 'GAGAL', 'hasil: ' || coalesce(v_r1::text, 'NULL') || ' / ' || coalesce(v_r2::text, 'NULL') || ' / ' || coalesce(v_r3::text, 'NULL'));
    raise notice 'R-RPC-07 booking tidak cocok: GAGAL';
  end if;
end $$;

-- ============================================================================
-- R-RPC-08: amount tidak cocok -> AMOUNT_MISMATCH (PM3: 50000 vs 100000).
-- ============================================================================
do $$
declare
  v_r jsonb;
begin
  select public.verify_payment_proof(
    'e3333333-3333-3333-3333-333333333333',
    'd1111111-1111-1111-1111-111111111111',
    'c1111111-1111-1111-1111-111111111111') into v_r;
  if (v_r->>'verified')::boolean is false and v_r->>'reason' = 'AMOUNT_MISMATCH' then
    insert into public._uji_rpc_results values ('R-RPC-08', 'LOLOS', 'amount salah: ' || v_r::text);
    raise notice 'R-RPC-08 amount tidak cocok: LOLOS';
  else
    insert into public._uji_rpc_results values ('R-RPC-08', 'GAGAL', 'hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-RPC-08 amount tidak cocok: GAGAL (%s)', coalesce(v_r::text, 'NULL');
  end if;
end $$;

-- ============================================================================
-- R-RPC-09: RPC ditolak untuk authenticated (42501 permission denied
--   for function) — GRANT hanya service_role.
-- ============================================================================
\echo '--- R-RPC-09: RPC sebagai authenticated -> HARUS DITOLAK ---'
set session authorization authenticated;
select set_config('sewaan.test_uid', 'c1111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_r jsonb;
begin
  begin
    select public.verify_payment_proof(
      'e1111111-1111-1111-1111-111111111111',
      'd1111111-1111-1111-1111-111111111111',
      'c1111111-1111-1111-1111-111111111111') into v_r;
    insert into public._uji_rpc_results values ('R-RPC-09', 'GAGAL', 'RPC oleh authenticated TIDAK ditolak, hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-RPC-09 authenticated: GAGAL (tidak ditolak!)';
  exception when insufficient_privilege then
    if sqlerrm like '%permission denied for function%' then
      insert into public._uji_rpc_results values ('R-RPC-09', 'LOLOS', 'ditolak GRANT: ' || left(sqlerrm, 100));
      raise notice 'R-RPC-09 authenticated: LOLOS (ditolak GRANT)';
    else
      insert into public._uji_rpc_results values ('R-RPC-09', 'GAGAL', 'ditolak tapi bukan GRANT fungsi: ' || left(sqlerrm, 100));
      raise notice 'R-RPC-09 authenticated: GAGAL (ditolak bukan oleh GRANT: %)', left(sqlerrm, 100);
    end if;
  end;
end $$;
reset session authorization;

-- ============================================================================
-- R-RPC-10: RPC ditolak untuk anon (42501 permission denied for function).
-- ============================================================================
\echo '--- R-RPC-10: RPC sebagai anon -> HARUS DITOLAK ---'
set session authorization anon;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"anon"}', false);
do $$
declare
  v_r jsonb;
begin
  begin
    select public.verify_payment_proof(
      'e1111111-1111-1111-1111-111111111111',
      'd1111111-1111-1111-1111-111111111111',
      'c1111111-1111-1111-1111-111111111111') into v_r;
    insert into public._uji_rpc_results values ('R-RPC-10', 'GAGAL', 'RPC oleh anon TIDAK ditolak, hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-RPC-10 anon: GAGAL (tidak ditolak!)';
  exception when insufficient_privilege then
    if sqlerrm like '%permission denied for function%' then
      insert into public._uji_rpc_results values ('R-RPC-10', 'LOLOS', 'ditolak GRANT: ' || left(sqlerrm, 100));
      raise notice 'R-RPC-10 anon: LOLOS (ditolak GRANT)';
    else
      insert into public._uji_rpc_results values ('R-RPC-10', 'GAGAL', 'ditolak tapi bukan GRANT fungsi: ' || left(sqlerrm, 100));
      raise notice 'R-RPC-10 anon: GAGAL (ditolak bukan oleh GRANT: %)', left(sqlerrm, 100);
    end if;
  end;
end $$;
reset session authorization;

-- ============================================================================
-- R-RPC-11: RPC berhasil untuk service_role -> {"verified": true}.
-- ============================================================================
\echo '--- R-RPC-11: RPC sebagai service_role -> HARUS BERHASIL ---'
set session authorization service_role;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
do $$
declare
  v_r jsonb;
begin
  select public.verify_payment_proof(
    'e1111111-1111-1111-1111-111111111111',
    'd1111111-1111-1111-1111-111111111111',
    'c1111111-1111-1111-1111-111111111111') into v_r;
  if (v_r->>'verified')::boolean is true then
    insert into public._uji_rpc_results values ('R-RPC-11', 'LOLOS', 'service_role verified=true: ' || v_r::text);
    raise notice 'R-RPC-11 service_role: LOLOS';
  else
    insert into public._uji_rpc_results values ('R-RPC-11', 'GAGAL', 'hasil: ' || coalesce(v_r::text, 'NULL'));
    raise notice 'R-RPC-11 service_role: GAGAL (%s)', coalesce(v_r::text, 'NULL');
  end if;
exception when others then
  insert into public._uji_rpc_results values ('R-RPC-11', 'GAGAL', 'error: ' || left(sqlerrm, 120));
  raise notice 'R-RPC-11 service_role: GAGAL (error: %)', left(sqlerrm, 120);
end $$;
reset session authorization;

-- ============================================================================
-- R-RPC-12: RLS pada storage.objects tetap aktif untuk pemanggil langsung.
--   (a) authenticated C2 (bukan pemilik) TIDAK melihat objek payment_proofs
--       milik C1; (b) kontrol positif: C1 (pemilik) melihat objeknya sendiri.
--   Policy payment_proofs_select (0006) memakai kolom owner (uuid) — jadi
--   fixture mengisi owner DAN owner_id.
-- ============================================================================
\echo '--- R-RPC-12: RLS storage.objects untuk pemanggil langsung ---'
set session authorization authenticated;
select set_config('sewaan.test_uid', 'c2222222-2222-2222-2222-222222222222', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_n_other int;
  v_n_owner int;
begin
  select count(*) into v_n_other from storage.objects
   where bucket_id = 'payment_proofs'
     and name = 'c1111111-1111-1111-1111-111111111111/d1111111-1111-1111-1111-111111111111.jpg';
  perform set_config('sewaan.test_uid', 'c1111111-1111-1111-1111-111111111111', false);
  select count(*) into v_n_owner from storage.objects
   where bucket_id = 'payment_proofs'
     and name = 'c1111111-1111-1111-1111-111111111111/d1111111-1111-1111-1111-111111111111.jpg';
  if v_n_other = 0 and v_n_owner = 1 then
    insert into public._uji_rpc_results values ('R-RPC-12', 'LOLOS', 'RLS aktif: bukan-pemilik melihat 0 baris, pemilik melihat 1 baris');
    raise notice 'R-RPC-12 RLS storage.objects: LOLOS';
  else
    insert into public._uji_rpc_results values ('R-RPC-12', 'GAGAL', format('bukan-pemilik=%s baris, pemilik=%s baris', v_n_other, v_n_owner));
    raise notice 'R-RPC-12 RLS storage.objects: GAGAL (bukan-pemilik=%s, pemilik=%s)', v_n_other, v_n_owner;
  end if;
end $$;
reset session authorization;

-- Bersihkan GUC identitas simulasi agar file uji berikutnya mulai bersih.
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
select set_config('sewaan.internal_update', 'false', false);

-- Ringkasan + GERBANG (G): gagalkan file ini bila ada satu pun GAGAL.
select test_id, hasil, detail from public._uji_rpc_results order by test_id;
select 'UJI RPC LOLOS: ' || count(*) from public._uji_rpc_results where hasil = 'LOLOS';
select 'UJI RPC GAGAL: ' || count(*) from public._uji_rpc_results where hasil = 'GAGAL';
do $$
begin
  if exists (select 1 from public._uji_rpc_results where hasil = 'GAGAL') then
    raise exception 'SEWAAN: ada uji RPC verify_payment_proof GAGAL (lihat public._uji_rpc_results) — suite DIHENTIKAN';
  end if;
end $$;
