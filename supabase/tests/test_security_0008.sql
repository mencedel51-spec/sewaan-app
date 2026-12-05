-- ============================================================================
-- SEWAAN — Uji keamanan migrasi 0008 (lokal, PostgreSQL 16).
-- Dijalankan SETELAH test_functional.sql + test_rls.sql, dalam SATU sesi
-- psql sebagai superuser postgres.
--
-- SIMULASI PERAN (keterbatasan harness — baca sebelum menilai hasil):
--  * PostgREST tidak ada di harness. Peran disimulasikan dengan
--    `SET SESSION AUTHORIZATION <peran>` (hanya bisa dilakukan superuser;
--    ini MENGUBAH session_user — persis yang diuji K11/S-B2-local-session-user) plus
--    GUC stub: sewaan.test_uid (= auth.uid()) dan request.jwt.claims
--    (= klaim JWT; di Cloud berasal dari JWT yang divalidasi PostgREST
--    dan tidak dapat dipalsukan klien — di sini disetel manual karena
--    itulah cara simulasinya; yang diuji adalah LOGIKA guard/fungsi,
--    bukan validasi JWT itu sendiri).
--  * SET ROLE saja TIDAK CUKUP untuk menguji B2: SET ROLE tidak mengubah
--    session_user (tetap 'postgres'), sehingga pengecualian bootstrap
--    akan salah lolos. Semua uji peran di file ini memakai
--    SET SESSION AUTHORIZATION + RESET SESSION AUTHORIZATION.
--  * service_role lokal diberi BYPASSRLS di setup_stubs (seperti Cloud).
--  * Setiap uji mencatat ID + LOLOS/GAGAL + detail ke
--    public._uji_security_results; ringkasan di akhir file.
--  * Pernyataan yang HARUS gagal dibungkus DO ... EXCEPTION agar psql
--    (ON_ERROR_STOP=1) tidak menghentikan suite.
-- ============================================================================

drop table if exists public._uji_security_results;
create table public._uji_security_results (
  test_id text primary key,
  hasil text not null check (hasil in ('LOLOS', 'GAGAL')),
  detail text
);
grant select, insert, update, delete on public._uji_security_results
  to anon, authenticated, service_role;

-- ---------- Fixture uji keamanan (UUID tetap agar mudah dilacak) ----------
insert into auth.users (id, email) values
  ('44444444-4444-4444-4444-444444444444', 'pelanggan2@contoh.id'),
  ('55555555-5555-5555-5555-555555555555', 'mitra2@contoh.id'),
  ('66666666-6666-6666-6666-666666666666', 'calonadmin@contoh.id'),
  -- Baris auth untuk skenario eskalasi (public.users-nya diuji di bawah).
  ('77777777-7777-7777-7777-777777777777', 'jahat@contoh.id'),
  ('88888888-8888-8888-8888-888888888888', 'baru@contoh.id')
on conflict (id) do nothing;

insert into public.users (id, role, full_name, phone) values
  ('44444444-4444-4444-4444-444444444444', 'customer', 'Pelanggan Dua', '+6281234567900'),
  ('55555555-5555-5555-5555-555555555555', 'partner', 'Mitra Dua', '+6281234567901')
on conflict (id) do nothing;

insert into public.customer_profiles (user_id) values
  ('44444444-4444-4444-4444-444444444444')
on conflict (user_id) do nothing;

insert into public.partner_profiles (user_id, display_name, verification_status, is_online, base_lat, base_lng)
values ('55555555-5555-5555-5555-555555555555', 'Mitra Dua Belum Verifikasi', 'pending', false, -6.2000, 106.8000)
on conflict (user_id) do nothing;

-- Booking fixture (mitra 2222 terverifikasi + online, layanan uji).
-- BK_S3..BK_R1: aaaaaaaa-...-1 s.d. ...-12 ; BK_S15: ...-15.
insert into public.bookings
  (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
   service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
select v.id, v.cust, pp.id, ps.id,
  'Jl. Contoh No. 1, Neglasari, Tangerang', now() + interval '2 hours',
  100000, 0, 100000, 0, 100000, 'cash'
from (values
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1'::uuid, '11111111-1111-1111-1111-111111111111'::uuid),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa2'::uuid, '11111111-1111-1111-1111-111111111111'::uuid),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa3'::uuid, '11111111-1111-1111-1111-111111111111'::uuid),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa4'::uuid, '11111111-1111-1111-1111-111111111111'::uuid),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5'::uuid, '11111111-1111-1111-1111-111111111111'::uuid),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa6'::uuid, '44444444-4444-4444-4444-444444444444'::uuid),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa7'::uuid, '44444444-4444-4444-4444-444444444444'::uuid),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa8'::uuid, '44444444-4444-4444-4444-444444444444'::uuid),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa9'::uuid, '44444444-4444-4444-4444-444444444444'::uuid),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa10'::uuid, '44444444-4444-4444-4444-444444444444'::uuid),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa11'::uuid, '44444444-4444-4444-4444-444444444444'::uuid),
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa12'::uuid, '44444444-4444-4444-4444-444444444444'::uuid)
) as v(id, cust)
join public.partner_profiles pp on pp.user_id = '22222222-2222-2222-2222-222222222222'
join public.partner_services ps on ps.partner_id = pp.id
where ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji')
on conflict (id) do nothing;

-- BK_S6b (aaaaaaaa...4) dibuat kedaluwarsa untuk auto-cancel.
-- (P2 — 5 Des 2026): UPDATE ini hanya mengubah created_at (kolom setup),
-- tetapi guard_bookings_update (0008 §8) tetap memeriksa "catatan" sesudah
-- daftar kolom terproteksi: sebagai postgres tanpa auth.uid(), customer_id
-- != auth.uid() sehingga ditolak 'hanya pelanggan pemilik yang boleh
-- mengubah catatan' dan suite berhenti (ON_ERROR_STOP=1). Bungkus dengan
-- flag internal (setup sistem, bukan aksi pengguna) agar fixture dapat
-- dibuat; ini BUKAN pelonggaran guard — guard tetap diuji S-F2/S1c.
begin;
select set_config('sewaan.internal_update', 'true', true);
update public.bookings set created_at = now() - interval '20 minutes'
 where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa4';
commit;

-- Payment fixture.
insert into public.payments
  (id, booking_id, method, status, amount, gateway, gateway_ref, idempotency_key, paid_at)
values
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb1', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa6', 'bank_transfer', 'unpaid', 100000, 'manual', null, 'sec-pay-a', null),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb2', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa7', 'bank_transfer', 'unpaid', 100000, 'manual', null, 'sec-pay-b', null),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb3', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa8', 'cash', 'unpaid', 100000, null, null, 'sec-pay-cash', null),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb4', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa9', 'bank_transfer', 'paid', 100000, 'manual', null, 'sec-pay-paid', now()),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb5', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa10', 'qris', 'unpaid', 100000, 'xendit', 'inv-sec-001', 'sec-pay-x1', null),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb6', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa11', 'qris', 'unpaid', 100000, 'xendit', 'inv-sec-002', 'sec-pay-x2', null),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb7', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa12', 'qris', 'paid', 100000, 'xendit', 'inv-sec-003', 'sec-pay-r1', now())
on conflict (id) do nothing;

-- File storage fixture (owner_id = teks UID; owner = uuid).
insert into storage.objects (bucket_id, name, owner, owner_id) values
  ('payment_proofs', '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa6.jpg',
   '44444444-4444-4444-4444-444444444444', '44444444-4444-4444-4444-444444444444'),
  ('payment_proofs', '11111111-1111-1111-1111-111111111111/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa6.jpg',
   '11111111-1111-1111-1111-111111111111', '11111111-1111-1111-1111-111111111111'),
  ('avatars', '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa6.jpg',
   '44444444-4444-4444-4444-444444444444', '44444444-4444-4444-4444-444444444444'),
  ('payment_proofs', '11111111-1111-1111-1111-111111111111/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa7.jpg',
   '44444444-4444-4444-4444-444444444444', '44444444-4444-4444-4444-444444444444'),
  ('payment_proofs', '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa7.pdf',
   '44444444-4444-4444-4444-444444444444', '44444444-4444-4444-4444-444444444444')
on conflict do nothing;

\echo '--- S-R0: matriks helper 4 peran x 3 helper (tanpa JWT / anon / authenticated / admin / service_role) ---'
-- Tanpa JWT (postgres, GUC kosong): semua false.
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
do $$
declare
  v_ok boolean :=
    (select not public.is_admin() and not public.is_internal() and not public.is_service_role());
begin
  if v_ok then
    insert into public._uji_security_results values ('S-R0a', 'LOLOS', 'tanpa JWT: admin=false internal=false service=false');
    raise notice 'S-R0a tanpa JWT: LOLOS';
  else
    insert into public._uji_security_results values ('S-R0a', 'GAGAL', 'tanpa JWT: ada helper true');
    raise notice 'S-R0a tanpa JWT: GAGAL';
  end if;
end $$;
-- Authenticated customer (CUST1): admin=false, service=false.
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_ok boolean :=
    (select not public.is_admin() and not public.is_internal() and not public.is_service_role());
begin
  if v_ok then
    insert into public._uji_security_results values ('S-R0b', 'LOLOS', 'customer: admin=false internal=false service=false');
    raise notice 'S-R0b customer: LOLOS';
  else
    insert into public._uji_security_results values ('S-R0b', 'GAGAL', 'customer: ada helper true');
    raise notice 'S-R0b customer: GAGAL';
  end if;
end $$;
-- Admin (ADMIN_U): admin=true, service=false.
select set_config('sewaan.test_uid', '33333333-3333-3333-3333-333333333333', false);
do $$
declare
  v_ok boolean :=
    (select public.is_admin() and not public.is_internal() and not public.is_service_role());
begin
  if v_ok then
    insert into public._uji_security_results values ('S-R0c', 'LOLOS', 'admin: admin=true service=false');
    raise notice 'S-R0c admin: LOLOS';
  else
    insert into public._uji_security_results values ('S-R0c', 'GAGAL', 'admin: helper tidak sesuai');
    raise notice 'S-R0c admin: GAGAL';
  end if;
end $$;
-- Service role: service=true, admin=false (auth.uid NULL).
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
do $$
declare
  v_ok boolean :=
    (select public.is_service_role() and not public.is_admin() and not public.is_internal());
begin
  if v_ok then
    insert into public._uji_security_results values ('S-R0d', 'LOLOS', 'service_role: service=true admin=false');
    raise notice 'S-R0d service_role: LOLOS';
  else
    insert into public._uji_security_results values ('S-R0d', 'GAGAL', 'service_role: helper tidak sesuai');
    raise notice 'S-R0d service_role: GAGAL';
  end if;
end $$;
-- Klaim tak dikenal: service=false (fail closed). Klaim JSON rusak: error (fail closed).
select set_config('request.jwt.claims', '{"role":"superuser"}', false);
do $$
declare
  v_ok boolean := (select not public.is_service_role());
begin
  if v_ok then
    insert into public._uji_security_results values ('S-R0e', 'LOLOS', 'klaim tak dikenal: service=false');
    raise notice 'S-R0e klaim tak dikenal: LOLOS';
  else
    insert into public._uji_security_results values ('S-R0e', 'GAGAL', 'klaim tak dikenal: service=true');
    raise notice 'S-R0e klaim tak dikenal: GAGAL';
  end if;
end $$;
select set_config('request.jwt.claims', '{bukan-json', false);
-- P3-(c): klaim JSON rusak kini mengembalikan false (BUKAN error) — tetap
-- fail closed, tanpa menggagalkan pernyataan pemanggil. Perilaku lama
-- (error) diganti; bila klaim rusak harus error lagi, revisi fungsi.
do $$
declare
  v_ok boolean := (select not public.is_service_role());
begin
  if v_ok then
    insert into public._uji_security_results values ('S-R0f', 'LOLOS', 'klaim JSON rusak -> false (fail closed, tanpa error)');
    raise notice 'S-R0f klaim JSON rusak: LOLOS (false, tanpa error)';
  else
    insert into public._uji_security_results values ('S-R0f', 'GAGAL', 'klaim JSON rusak -> true');
    raise notice 'S-R0f klaim JSON rusak: GAGAL (true)';
  end if;
end $$;
-- S-R0g: klaim JSON bukan objek (string skalar / null) -> false.
select set_config('request.jwt.claims', '"service_role"', false);
do $$
declare
  v_ok boolean := (select not public.is_service_role());
begin
  if v_ok then
    insert into public._uji_security_results values ('S-R0g', 'LOLOS', 'klaim string skalar -> false');
    raise notice 'S-R0g klaim string skalar: LOLOS (false)';
  else
    insert into public._uji_security_results values ('S-R0g', 'GAGAL', 'klaim string skalar -> true');
    raise notice 'S-R0g klaim string skalar: GAGAL (true)';
  end if;
end $$;
select set_config('request.jwt.claims', 'null', false);
do $$
declare
  v_ok boolean := (select not public.is_service_role());
begin
  if v_ok then
    insert into public._uji_security_results values ('S-R0g2', 'LOLOS', 'klaim null -> false');
    raise notice 'S-R0g2 klaim null: LOLOS (false)';
  else
    insert into public._uji_security_results values ('S-R0g2', 'GAGAL', 'klaim null -> true');
    raise notice 'S-R0g2 klaim null: GAGAL (true)';
  end if;
end $$;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S1/S2/S-B2: privilege escalation users (INSERT) ---'
-- S1: authenticated (CUST2) mencoba INSERT users role=admin -> HARUS GAGAL.
set session authorization authenticated;
select set_config('sewaan.test_uid', '44444444-4444-4444-4444-444444444444', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  begin
    insert into public.users (id, role, full_name) values
      ('77777777-7777-7777-7777-777777777777', 'admin', 'Jahat');
    insert into public._uji_security_results values ('S1', 'GAGAL', 'INSERT admin oleh authenticated tidak ditolak');
    raise notice 'S1 INSERT admin oleh authenticated: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2 — 5 Des 2026) Atribusi: penolakan HARUS dari trigger
    -- guard_users_insert ('pendaftaran hanya boleh sebagai customer aktif'),
    -- dibuktikan probing langsung — BUKAN RLS (policy dicek sesudah trigger
    -- untuk INSERT ini). Sembarang error lain = GAGAL.
    if sqlerrm like '%pendaftaran hanya boleh sebagai customer aktif%' then
      insert into public._uji_security_results values ('S1', 'LOLOS', 'ditolak guard insert: ' || left(sqlerrm, 100));
      raise notice 'S1 INSERT admin oleh authenticated: LOLOS (ditolak guard: %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S1', 'GAGAL', 'ditolak tapi bukan oleh guard insert: ' || left(sqlerrm, 100));
      raise notice 'S1 INSERT admin oleh authenticated: GAGAL (ditolak bukan oleh guard: %)', sqlerrm;
    end if;
  end;
end $$;
-- S1b: INSERT customer milik ORANG LAIN (id != auth.uid) -> HARUS GAGAL (policy B1).
do $$
begin
  begin
    insert into public.users (id, role, full_name) values
      ('33333333-3333-3333-3333-333333333333', 'customer', 'Palsu');
    insert into public._uji_security_results values ('S1b', 'GAGAL', 'INSERT atas nama orang lain tidak ditolak');
    raise notice 'S1b INSERT atas nama orang lain: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2 — 5 Des 2026) Atribusi: penolakan HARUS dari policy RLS
    -- (42501 + 'row-level security policy'), dibuktikan probing langsung.
    if sqlstate = '42501' and sqlerrm like '%row-level security policy%' then
      insert into public._uji_security_results values ('S1b', 'LOLOS', 'ditolak RLS: ' || left(sqlerrm, 100));
      raise notice 'S1b INSERT atas nama orang lain: LOLOS (ditolak RLS: %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S1b', 'GAGAL', 'ditolak tapi bukan oleh RLS: ' || left(sqlerrm, 100));
      raise notice 'S1b INSERT atas nama orang lain: GAGAL (ditolak bukan oleh RLS: %)', sqlerrm;
    end if;
  end;
end $$;
-- S2: registrasi normal — INSERT customer milik sendiri -> LOLOS.
do $$
begin
  begin
    -- Baris public.users CUST2 sudah ada dari fixture; uji insert dengan
    -- id baru (8888..., auth row sudah disiapkan di fixture) sebagai diri
    -- sendiri + role customer:
    perform set_config('sewaan.test_uid', '88888888-8888-8888-8888-888888888888', false);
    insert into public.users (id, role, full_name) values
      ('88888888-8888-8888-8888-888888888888', 'customer', 'Pengguna Baru');
    if (select role = 'customer' and is_active from public.users where id = '88888888-8888-8888-8888-888888888888') then
      insert into public._uji_security_results values ('S2', 'LOLOS', 'INSERT customer sendiri berhasil, role=customer is_active=true');
      raise notice 'S2 registrasi customer-only: LOLOS';
    else
      insert into public._uji_security_results values ('S2', 'GAGAL', 'baris terbentuk tapi role/is_active salah');
      raise notice 'S2 registrasi customer-only: GAGAL';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S2', 'GAGAL', 'INSERT customer sendiri ditolak: ' || left(sqlerrm, 100));
    raise notice 'S2 registrasi customer-only: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
-- S-B2-local-session-user (analog lokal — BUKAN tes pooler Supabase; probe pooler nyata tetap gerbang Cloud): session_user di sesi ini HARUS 'authenticated'
-- (bukan 'postgres') — bukti SET SESSION AUTHORIZATION benar-benar mengubah
-- session_user, sehingga pengecualian bootstrap tidak lolos di sini.
do $$
begin
  if session_user = 'authenticated' then
    insert into public._uji_security_results values ('S-B2-local-session-user', 'LOLOS', 'session_user=authenticated pada sesi API-simulasi');
    raise notice 'S-B2-local-session-user session_user=authenticated: LOLOS';
  else
    insert into public._uji_security_results values ('S-B2-local-session-user', 'GAGAL', 'session_user=' || session_user);
    raise notice 'S-B2-local-session-user: GAGAL (session_user=%)', session_user;
  end if;
end $$;
-- S1c: UPDATE role diri sendiri jadi admin (authenticated) -> HARUS GAGAL.
do $$
begin
  begin
    perform set_config('sewaan.test_uid', '88888888-8888-8888-8888-888888888888', false);
    update public.users set role = 'admin' where id = '88888888-8888-8888-8888-888888888888';
    insert into public._uji_security_results values ('S1c', 'GAGAL', 'UPDATE role sendiri jadi admin tidak ditolak');
    raise notice 'S1c UPDATE role sendiri jadi admin: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2 — 5 Des 2026) Atribusi: penolakan HARUS dari trigger
    -- guard_users_role_change ('hanya admin yang boleh mengubah
    -- role/status akun'), dibuktikan probing langsung.
    if sqlerrm like '%hanya admin yang boleh mengubah role/status akun%' then
      insert into public._uji_security_results values ('S1c', 'LOLOS', 'ditolak guard role: ' || left(sqlerrm, 100));
      raise notice 'S1c UPDATE role sendiri jadi admin: LOLOS (ditolak guard: %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S1c', 'GAGAL', 'ditolak tapi bukan oleh guard role: ' || left(sqlerrm, 100));
      raise notice 'S1c UPDATE role sendiri jadi admin: GAGAL (ditolak bukan oleh guard: %)', sqlerrm;
    end if;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S2b: bootstrap admin sebagai postgres (session_user=postgres) ---'
do $$
begin
  if session_user <> 'postgres' then
    insert into public._uji_security_results values ('S2b', 'GAGAL', 'sesi ini bukan postgres, session_user=' || session_user);
    raise notice 'S2b bootstrap: GAGAL (bukan sesi postgres)';
  else
    begin
      insert into public.users (id, role, full_name) values
        ('66666666-6666-6666-6666-666666666666', 'admin', 'Admin Bootstrap');
      if (select role = 'admin' from public.users where id = '66666666-6666-6666-6666-666666666666') then
        insert into public._uji_security_results values ('S2b', 'LOLOS', 'INSERT admin sebagai postgres berhasil (pengecualian bootstrap)');
        raise notice 'S2b bootstrap sebagai postgres: LOLOS';
      else
        insert into public._uji_security_results values ('S2b', 'GAGAL', 'baris terbentuk tapi role bukan admin');
        raise notice 'S2b bootstrap sebagai postgres: GAGAL';
      end if;
    exception when others then
      insert into public._uji_security_results values ('S2b', 'GAGAL', 'INSERT admin sebagai postgres ditolak: ' || left(sqlerrm, 100));
      raise notice 'S2b bootstrap sebagai postgres: GAGAL (ditolak: %)', sqlerrm;
    end;
  end if;
end $$;

\echo '--- S3/S4: impersonasi transition_booking ---'
-- S3: CUST1 memanggil dengan p_actor_id milik PARTNER -> HARUS GAGAL (A1).
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  begin
    perform public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1', 'cancelled',
      '22222222-2222-2222-2222-222222222222', null);
    insert into public._uji_security_results values ('S3', 'GAGAL', 'impersonasi tidak ditolak');
    raise notice 'S3 impersonasi (actor orang lain): GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%p_actor_id harus sama dengan pengguna login%' then
      insert into public._uji_security_results values ('S3', 'LOLOS', 'ditolak A1: ' || left(sqlerrm, 80));
      raise notice 'S3 impersonasi: LOLOS (ditolak A1)';
    else
      insert into public._uji_security_results values ('S3', 'GAGAL', 'ditolak tapi bukan oleh A1: ' || left(sqlerrm, 100));
      raise notice 'S3 impersonasi: GAGAL (ditolak bukan oleh A1: %)', sqlerrm;
    end if;
  end;
  if (select status from public.bookings where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1') = 'pending' then
    raise notice 'S3 status BK_S3 tetap pending: LOLOS';
  else
    insert into public._uji_security_results values ('S3', 'GAGAL', 'status BK_S3 berubah padahal ditolak');
    raise notice 'S3 status BK_S3 berubah: GAGAL';
  end if;
end $$;
-- S4: CUST1 membatalkan booking miliknya sendiri -> LOLOS.
do $$
begin
  begin
    perform public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa2', 'cancelled',
      '11111111-1111-1111-1111-111111111111', 'Tidak jadi');
    if (select status from public.bookings where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa2') = 'cancelled' then
      insert into public._uji_security_results values ('S4', 'LOLOS', 'cancel oleh pemilik berhasil');
      raise notice 'S4 cancel oleh pemilik: LOLOS';
    else
      insert into public._uji_security_results values ('S4', 'GAGAL', 'tidak error tapi status bukan cancelled');
      raise notice 'S4 cancel oleh pemilik: GAGAL';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S4', 'GAGAL', 'cancel oleh pemilik ditolak: ' || left(sqlerrm, 100));
    raise notice 'S4 cancel oleh pemilik: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S5: anon memanggil RPC sensitif -> semua HARUS GAGAL ---'
set session authorization anon;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"anon"}', false);
do $$
declare
  v_fail int := 0;
  -- (P1 — 5 Des 2026) PERBAIKAN BLOK P2: v_total dipakai di bawah tapi
  -- TIDAK PERNAH dideklarasikan — suite abort di S5 dengan
  -- 'column "v_total" does not exist' (ON_ERROR_STOP=1) sehingga SEMUA
  -- uji keamanan setelah S5 tidak jalan. Nilai 4 = jumlah RPC yang diuji
  -- di blok ini (transition_booking, refresh_partner_rating,
  -- auto_cancel_stale_pending, notify_user). Bukan perubahan semantik.
  v_total int := 4;
  -- (P2 — 5 Des 2026) Atribusi S5: tiap RPC anon HARUS ditolak dengan
  -- 42501 'permission denied for function ...' (anon tidak punya EXECUTE,
  -- matriks S-A2). Error lain (mis. A1/guard) TIDAK dihitung sebagai
  -- penolakan yang dimaksud; dicatat di v_detail agar terlihat.
  v_detail text := '';
begin
  begin perform public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1', 'cancelled', '11111111-1111-1111-1111-111111111111', null);
  exception when others then
    if sqlstate = '42501' and sqlerrm like '%permission denied for function%transition_booking%' then v_fail := v_fail + 1;
    else v_detail := v_detail || 'transition_booking: ' || left(sqlerrm, 80) || '; '; end if; end;
  begin perform public.refresh_partner_rating((select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222'));
  exception when others then
    if sqlstate = '42501' and sqlerrm like '%permission denied for function%refresh_partner_rating%' then v_fail := v_fail + 1;
    else v_detail := v_detail || 'refresh_partner_rating: ' || left(sqlerrm, 80) || '; '; end if; end;
  begin perform public.auto_cancel_stale_pending();
  exception when others then
    if sqlstate = '42501' and sqlerrm like '%permission denied for function%auto_cancel_stale_pending%' then v_fail := v_fail + 1;
    else v_detail := v_detail || 'auto_cancel: ' || left(sqlerrm, 80) || '; '; end if; end;
  begin perform public.notify_user('11111111-1111-1111-1111-111111111111', null, 'x', 'y', 'booking_update');
  exception when others then
    if sqlstate = '42501' and sqlerrm like '%permission denied for function%notify_user%' then v_fail := v_fail + 1;
    else v_detail := v_detail || 'notify_user: ' || left(sqlerrm, 80) || '; '; end if; end;
  if v_fail = v_total then
    insert into public._uji_security_results values ('S5', 'LOLOS', 'anon: 4/4 RPC sensitif ditolak (42501 permission denied for function)');
    raise notice 'S5 anon RPC sensitif: LOLOS (4/4 ditolak)';
  else
    insert into public._uji_security_results values ('S5', 'GAGAL', format('anon: hanya %s/%s ditolak (42501); lain: %s', v_fail, v_total, v_detail));
    raise notice 'S5 anon RPC sensitif: GAGAL (hanya %s/%s ditolak; lain: %s)', v_fail, v_total, v_detail;
  end if;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S6: service_role transition + auto_cancel ---'
set session authorization service_role;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
do $$
declare
  n int;
begin
  begin
    perform public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa3', 'cancelled',
      '11111111-1111-1111-1111-111111111111', 'Dibatalkan server');
    if (select status from public.bookings where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa3') = 'cancelled' then
      insert into public._uji_security_results values ('S6a', 'LOLOS', 'service_role transition_booking dengan actor arbitrer berhasil');
      raise notice 'S6a service_role transition_booking: LOLOS';
    else
      insert into public._uji_security_results values ('S6a', 'GAGAL', 'tidak error tapi status bukan cancelled');
      raise notice 'S6a service_role transition_booking: GAGAL';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S6a', 'GAGAL', 'service_role transition ditolak: ' || left(sqlerrm, 100));
    raise notice 'S6a service_role transition_booking: GAGAL (ditolak: %)', sqlerrm;
  end;
  begin
    n := public.auto_cancel_stale_pending();
    if n >= 1 and (select status from public.bookings where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa4') = 'cancelled' then
      insert into public._uji_security_results values ('S6b', 'LOLOS', format('auto_cancel sebagai service_role membatalkan %s booking kedaluwarsa', n));
      raise notice 'S6b service_role auto_cancel: LOLOS (n=%)', n;
    else
      insert into public._uji_security_results values ('S6b', 'GAGAL', format('auto_cancel n=%s, status BK_S6b=%s', n, (select status from public.bookings where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa4')));
      raise notice 'S6b service_role auto_cancel: GAGAL (n=%)', n;
    end if;
  exception when others then
    insert into public._uji_security_results values ('S6b', 'GAGAL', 'auto_cancel sebagai service_role ditolak: ' || left(sqlerrm, 100));
    raise notice 'S6b service_role auto_cancel: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S7: admin memutuskan sengketa; customer biasa GAGAL ---'
-- BK_S7: mitra menyelesaikan, pelanggan membuka sengketa, admin memutuskan.
select set_config('sewaan.test_uid', '22222222-2222-2222-2222-222222222222', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
select public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5', 'accepted', '22222222-2222-2222-2222-222222222222', null);
select public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5', 'on_the_way', '22222222-2222-2222-2222-222222222222', null);
select public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5', 'in_progress', '22222222-2222-2222-2222-222222222222', null);
select public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5', 'completed', '22222222-2222-2222-2222-222222222222', null);
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5', 'disputed', '11111111-1111-1111-1111-111111111111', null);
do $$
begin
  begin
    perform public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5', 'completed',
      '11111111-1111-1111-1111-111111111111', null);
    insert into public._uji_security_results values ('S7a', 'GAGAL', 'customer memutuskan sengketa sendiri tidak ditolak');
    raise notice 'S7a customer memutuskan sengketa: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2 — 5 Des 2026) Atribusi: booking ...5 berstatus 'disputed' di
    -- titik ini, jadi penolakan HARUS dari cabang disputed transition_booking
    -- ('hanya admin yang boleh memutuskan sengketa', 0008 §6).
    if sqlerrm like '%hanya admin yang boleh memutuskan sengketa%' then
      insert into public._uji_security_results values ('S7a', 'LOLOS', 'ditolak (hanya admin): ' || left(sqlerrm, 100));
      raise notice 'S7a customer memutuskan sengketa: LOLOS (ditolak: %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S7a', 'GAGAL', 'ditolak tapi bukan oleh cabang sengketa: ' || left(sqlerrm, 100));
      raise notice 'S7a customer memutuskan sengketa: GAGAL (ditolak bukan oleh cabang sengketa: %)', sqlerrm;
    end if;
  end;
end $$;
select set_config('sewaan.test_uid', '33333333-3333-3333-3333-333333333333', false);
do $$
begin
  begin
    perform public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5', 'completed',
      '33333333-3333-3333-3333-333333333333', 'Sengketa diputuskan admin');
    if (select status from public.bookings where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5') = 'completed' then
      insert into public._uji_security_results values ('S7b', 'LOLOS', 'admin memutuskan sengketa -> completed');
      raise notice 'S7b admin memutuskan sengketa: LOLOS';
    else
      insert into public._uji_security_results values ('S7b', 'GAGAL', 'tidak error tapi status bukan completed');
      raise notice 'S7b admin memutuskan sengketa: GAGAL';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S7b', 'GAGAL', 'admin memutuskan sengketa ditolak: ' || left(sqlerrm, 100));
    raise notice 'S7b admin memutuskan sengketa: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S-A2: matriks EXECUTE vs PLAN v2 §4.3 (28 fungsi x 3 peran) ---'
do $$
declare
  v_bad int := 0;
  v_detail text := '';
  r record;
begin
  for r in
    select * from (values
      ('public.set_updated_at()', false, true, true),
      ('public.actor_id()', false, false, false),
      ('public.actor_role()', true, true, true),
      ('public.is_admin()', true, true, true),
      ('public.is_internal()', true, true, true),
      ('public.is_service_role()', true, true, true),
      ('public.guard_users_role_change()', false, true, true),
      ('public.guard_users_insert()', false, true, true),
      ('public.guard_customer_profile_counters()', false, true, true),
      ('public.guard_partner_profile_fields()', false, true, true),
      ('public.guard_bookings_update()', false, true, true),
      ('public.guard_bookings_price_insert()', false, true, true),
      ('public.guard_notifications_update()', false, true, true),
      ('public.guard_payout_account_verified()', false, true, true),
      ('public.guard_payments_proof_update()', false, true, true),
      ('public.get_commission_rate()', false, true, true),
      ('public.require_paid_before_completed()', false, true, true), -- FASE 1 E-H1: helper setting — authenticated + service_role.
      ('public.generate_booking_code()', false, false, true), -- P1-K16 (5 Des 2026): grant authenticated DICABUT (hanya service_role); INSERT pelanggan tetap jalan lewat trigger definer assign_booking_code.
      ('public.assign_booking_code()', false, true, true),
      ('public.notify_user(uuid, uuid, text, text, text)', false, false, false),
      ('public.refresh_partner_rating(uuid)', false, true, true),
      ('public.reviews_rating_trigger()', false, true, true),
      ('public.bookings_counter_trigger()', false, true, true),
      ('public.transition_booking(uuid, booking_status, uuid, text)', false, true, true),
      ('public.auto_cancel_stale_pending()', false, false, true),
      ('public.check_tile_rate_limit(text, text, integer)', false, false, true),
      ('public.verify_payment_proof(uuid, uuid, uuid)', false, false, true), -- FASE 1 (D-M4): RPC P0 kini dicakup S-A2 — HANYA service_role.
      ('public.confirm_manual_payment(uuid, uuid)', false, false, true) -- FASE 1 A-H1: RPC transaksional — HANYA service_role.
    ) as m(fn, exp_anon, exp_auth, exp_svc)
  loop
    if has_function_privilege('anon', r.fn, 'execute') is distinct from r.exp_anon
       or has_function_privilege('authenticated', r.fn, 'execute') is distinct from r.exp_auth
       or has_function_privilege('service_role', r.fn, 'execute') is distinct from r.exp_svc then
      v_bad := v_bad + 1;
      v_detail := v_detail || r.fn || ' (anon=' || has_function_privilege('anon', r.fn, 'execute')
        || ' auth=' || has_function_privilege('authenticated', r.fn, 'execute')
        || ' svc=' || has_function_privilege('service_role', r.fn, 'execute') || '); ';
    end if;
  end loop;
  if v_bad = 0 then
    insert into public._uji_security_results values ('S-A2', 'LOLOS', '28 fungsi x 3 peran cocok dengan matriks PLAN v2 §4.3 + guard_bookings_price_insert (P1-D) + generate_booking_code tanpa authenticated (P1-K16) + verify_payment_proof/confirm_manual_payment/require_paid_before_completed (FASE 1)');
    raise notice 'S-A2 matriks EXECUTE: LOLOS (28/28 cocok)';
  else
    insert into public._uji_security_results values ('S-A2', 'GAGAL', v_bad || ' fungsi menyimpang: ' || left(v_detail, 400));
    raise notice 'S-A2 matriks EXECUTE: GAGAL (%s menyimpang)', v_bad;
  end if;
end $$;

\echo '--- S-A2-trigger-ctx: panggil langsung fungsi trigger HARUS error konteks trigger (BUKAN penolakan izin) ---'
-- (P2 — 5 Des 2026) Nama lama 'S-A2-trigger' menyesatkan: pemanggilan
-- langsung fungsi trigger sebagai postgres (superuser, semua grant ada)
-- error BUKAN karena izin, melainkan karena konteks trigger hilang:
-- SQLSTATE 0A000 'trigger functions can only be called as triggers'
-- (dibuktikan probing langsung). Penolakan GRANT tetap dicakup S-A2
-- (matriks has_function_privilege), bukan di sini.
do $$
declare
  v_fail int := 0;
  v_detail text := '';
begin
  begin perform public.set_updated_at();
  exception when others then
    if sqlstate = '0A000' and sqlerrm like '%trigger functions can only be called as triggers%' then v_fail := v_fail + 1;
    else v_detail := v_detail || 'set_updated_at: ' || left(sqlerrm, 80) || '; '; end if; end;
  begin perform public.reviews_rating_trigger();
  exception when others then
    if sqlstate = '0A000' and sqlerrm like '%trigger functions can only be called as triggers%' then v_fail := v_fail + 1;
    else v_detail := v_detail || 'reviews_rating_trigger: ' || left(sqlerrm, 80) || '; '; end if; end;
  begin perform public.guard_bookings_update();
  exception when others then
    if sqlstate = '0A000' and sqlerrm like '%trigger functions can only be called as triggers%' then v_fail := v_fail + 1;
    else v_detail := v_detail || 'guard_bookings_update: ' || left(sqlerrm, 80) || '; '; end if; end;
  if v_fail = 3 then
    insert into public._uji_security_results values ('S-A2-trigger-ctx', 'LOLOS', '3/3 pemanggilan langsung fungsi trigger error konteks (0A000)');
    raise notice 'S-A2-trigger-ctx pemanggilan langsung fungsi trigger: LOLOS (3/3 error konteks)';
  else
    insert into public._uji_security_results values ('S-A2-trigger-ctx', 'GAGAL', format('hanya %s/3 error konteks (0A000); lain: %s', v_fail, v_detail));
    raise notice 'S-A2-trigger-ctx: GAGAL (hanya %s/3 error konteks; lain: %s)', v_fail, v_detail;
  end if;
end $$;

\echo '--- S-A3: owner + search_path SECURITY DEFINER ---'
do $$
declare
  v_n int;
  v_own int;
begin
  select count(*) into v_n from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname in ('actor_role', 'guard_users_role_change', 'refresh_partner_rating',
                       'transition_booking', 'auto_cancel_stale_pending', 'generate_booking_code',
                       'assign_booking_code', 'verify_payment_proof', 'confirm_manual_payment')
     -- proconfig menyimpan SET search_path = '' sebagai elemen 'search_path=""'.
     and p.prosecdef and 'search_path=""' = any (p.proconfig);
  select count(*) into v_own from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname in ('actor_role', 'guard_users_role_change', 'refresh_partner_rating',
                       'transition_booking', 'auto_cancel_stale_pending', 'generate_booking_code',
                       'assign_booking_code', 'verify_payment_proof', 'confirm_manual_payment')
     and p.proowner = 'postgres'::regrole;
  if v_n = 9 and v_own = 9 then
    insert into public._uji_security_results values ('S-A3', 'LOLOS', '9 SECURITY DEFINER: search_path='''' + owner postgres (termasuk generate_booking_code + assign_booking_code + verify_payment_proof + confirm_manual_payment, P1-K16 + P0 + FASE 1 A-H1)');
    raise notice 'S-A3 definer search_path + owner: LOLOS (9/9)';
  else
    insert into public._uji_security_results values ('S-A3', 'GAGAL', format('search_path pin=%s/9, owner postgres=%s/9', v_n, v_own));
    raise notice 'S-A3 definer search_path + owner: GAGAL (pin=%s/9, owner=%s/9)', v_n, v_own;
  end if;
  -- check_tile_rate_limit juga harus '' (koreksi 0007:100 dari 'public').
  if exists (select 1 from pg_proc where proname = 'check_tile_rate_limit' and 'search_path=""' = any (proconfig)) then
    insert into public._uji_security_results values ('S-A3b', 'LOLOS', 'check_tile_rate_limit search_path=''''');
    raise notice 'S-A3b check_tile_rate_limit search_path: LOLOS';
  else
    insert into public._uji_security_results values ('S-A3b', 'GAGAL', 'check_tile_rate_limit search_path bukan ''''');
    raise notice 'S-A3b check_tile_rate_limit search_path: GAGAL';
  end if;
end $$;

\echo '--- S-GEN: generate_booking_code global, bukan per-RLS (DEV-GEN) ---'
-- P1-K16 (5 Des 2026): pemanggilan LANGSUNG sebagai authenticated kini
-- SENGAJA permission denied (grant authenticated dicabut — lihat
-- S-GEN-rpc-auth), sehingga uji ini menjalankan generator sebagai
-- service_role. Yang tetap diuji: kode = global count+1 + SECURITY
-- DEFINER=true. Bukti "global, bukan per-RLS" untuk pemanggil
-- authenticated PINDAH ke jalur INSERT di S-GEN-grant: kode yang
-- ditetapkan trigger definer untuk pelanggan (yang RLS-nya hanya melihat
-- booking miliknya) dibandingkan dengan global count+1 yang dihitung
-- sebagai postgres — bila generator masih per-RLS, kode itu akan
-- bertabrakan/salah. Tanpa adaptasi ini, DO block di bawah akan
-- melempar permission denied TANPA exception handler dan menghentikan
-- seluruh suite (ON_ERROR_STOP=1).
do $$
declare
  v_expected text;
begin
  select 'SWN-' || to_char(now() at time zone 'Asia/Jakarta', 'YYYYMMDD') || '-'
    || lpad((count(*) + 1)::text, 4, '0') into v_expected from public.bookings;
  perform set_config('sewaan.test_gen_expected', v_expected, false);
end $$;
set session authorization service_role;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
do $$
declare
  v_code text := public.generate_booking_code();
  v_exp text := current_setting('sewaan.test_gen_expected', true);
  v_def boolean;
begin
  select prosecdef into v_def from pg_proc where proname = 'generate_booking_code';
  if v_code = v_exp and coalesce(v_def, false) then
    insert into public._uji_security_results values ('S-GEN', 'LOLOS', format('sebagai service_role: %s = global count+1, SECURITY DEFINER=true', v_code));
    raise notice 'S-GEN generator global: LOLOS (%s)', v_code;
  else
    insert into public._uji_security_results values ('S-GEN', 'GAGAL', format('kode=%s harap=%s, definer=%s', v_code, v_exp, v_def));
    raise notice 'S-GEN generator global: GAGAL (kode=%s harap=%s definer=%s)', v_code, v_exp, v_def;
  end if;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
select set_config('sewaan.test_gen_expected', '', false);

\echo '--- S-GEN-grant (P1-K16): K-16 DITUTUP — grant authenticated pada generator DICABUT, INSERT tetap berhasil ---'
-- Desain baru (0008 §7 + §14): assign_booking_code SECURITY DEFINER, jadi
-- pemanggilan bersarang ke generate_booking_code() diperiksa sebagai owner
-- (postgres). Grant EXECUTE authenticated pada generator sudah dicabut di
-- migrasi (hanya service_role). TES PENENTU: INSERT booking sebagai
-- authenticated HARUS BERHASIL — bila gagal, desain salah (jangan akali
-- tesnya). Kode yang ditetapkan trigger dibandingkan dengan global count+1
-- yang dihitung sebagai postgres SEBELUM insert: pelanggan (RLS hanya
-- melihat booking miliknya) tetap mendapat kode global — bukti generator
-- bekerja global lewat trigger definer (lanjutan bukti S-GEN untuk
-- pemanggil authenticated).
-- Verifikasi grant yang dicabut TIDAK PERNAH dikembalikan di sini (tidak
-- ada lagi revoke/grant dalam tes ini — keadaan akhir 0008 yang diuji
-- adalah keadaan produksinya).
do $$
declare
  v_expected text;
begin
  select 'SWN-' || to_char(now() at time zone 'Asia/Jakarta', 'YYYYMMDD') || '-'
    || lpad((count(*) + 1)::text, 4, '0') into v_expected
    from public.bookings
   where booking_code like 'SWN-' || to_char(now() at time zone 'Asia/Jakarta', 'YYYYMMDD') || '-%';
  perform set_config('sewaan.test_gen_expected', v_expected, false);
end $$;
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_exp text := current_setting('sewaan.test_gen_expected', true);
  v_code text;
begin
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    select 'dddddddd-dddd-dddd-dddd-dddddddddd31', '11111111-1111-1111-1111-111111111111', v.id, ps.id,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash'
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
    where v.display_name = 'Mitra Uji Bersih'
      and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
    select booking_code into v_code from public.bookings where id = 'dddddddd-dddd-dddd-dddd-dddddddddd31';
    if v_code = v_exp then
      insert into public._uji_security_results values ('S-GEN-grant', 'LOLOS', format('INSERT sebagai authenticated berhasil TANPA grant generator; kode %s = global count+1 (K-16 tertutup)', v_code));
      raise notice 'S-GEN-grant: LOLOS (insert berhasil, kode global %s)', v_code;
    else
      insert into public._uji_security_results values ('S-GEN-grant', 'GAGAL', format('INSERT berhasil tapi kode=%s, harap global %s (generator tidak global lewat trigger?)', v_code, v_exp));
      raise notice 'S-GEN-grant: GAGAL (kode=%s harap=%s)', v_code, v_exp;
    end if;
  exception when others then
    insert into public._uji_security_results values ('S-GEN-grant', 'GAGAL', 'TES PENENTU K-16 GAGAL — INSERT booking sebagai authenticated ditolak setelah grant dicabut (desain salah, jangan akali tesnya): ' || left(sqlerrm, 120));
    raise notice 'S-GEN-grant: GAGAL (tes penentu K-16: %)', sqlerrm;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
select set_config('sewaan.test_gen_expected', '', false);
-- S-GEN-rpc-auth: RPC LANGSUNG generate_booking_code sebagai authenticated HARUS permission denied.
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_code text;
begin
  begin
    v_code := public.generate_booking_code();
    insert into public._uji_security_results values ('S-GEN-rpc-auth', 'GAGAL', format('RPC langsung sebagai authenticated tidak ditolak (kode %s)', v_code));
    raise notice 'S-GEN-rpc-auth: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%permission denied%generate_booking_code%' then
      insert into public._uji_security_results values ('S-GEN-rpc-auth', 'LOLOS', 'RPC langsung sebagai authenticated ditolak permission denied generate_booking_code');
      raise notice 'S-GEN-rpc-auth: LOLOS (permission denied)';
    else
      insert into public._uji_security_results values ('S-GEN-rpc-auth', 'GAGAL', 'ditolak tapi bukan permission denied generate_booking_code: ' || left(sqlerrm, 100));
      raise notice 'S-GEN-rpc-auth: GAGAL (ditolak bukan oleh grant: %)', sqlerrm;
    end if;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
-- S-GEN-rpc-anon: RPC LANGSUNG generate_booking_code sebagai anon HARUS permission denied.
set session authorization anon;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"anon"}', false);
do $$
declare
  v_code text;
begin
  begin
    v_code := public.generate_booking_code();
    insert into public._uji_security_results values ('S-GEN-rpc-anon', 'GAGAL', format('RPC langsung sebagai anon tidak ditolak (kode %s)', v_code));
    raise notice 'S-GEN-rpc-anon: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%permission denied%generate_booking_code%' then
      insert into public._uji_security_results values ('S-GEN-rpc-anon', 'LOLOS', 'RPC langsung sebagai anon ditolak permission denied generate_booking_code');
      raise notice 'S-GEN-rpc-anon: LOLOS (permission denied)';
    else
      insert into public._uji_security_results values ('S-GEN-rpc-anon', 'GAGAL', 'ditolak tapi bukan permission denied generate_booking_code: ' || left(sqlerrm, 100));
      raise notice 'S-GEN-rpc-anon: GAGAL (ditolak bukan oleh grant: %)', sqlerrm;
    end if;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
-- S-GEN-rpc-svc: RPC LANGSUNG generate_booking_code sebagai service_role HARUS berhasil.
set session authorization service_role;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
do $$
declare
  v_code text;
begin
  begin
    v_code := public.generate_booking_code();
    if v_code ~ '^SWN-[0-9]{8}-[0-9]{4,}$' then
      insert into public._uji_security_results values ('S-GEN-rpc-svc', 'LOLOS', format('RPC langsung sebagai service_role berhasil: %s', v_code));
      raise notice 'S-GEN-rpc-svc: LOLOS (%s)', v_code;
    else
      insert into public._uji_security_results values ('S-GEN-rpc-svc', 'GAGAL', format('RPC service_role berhasil tapi kode salah: %s', v_code));
      raise notice 'S-GEN-rpc-svc: GAGAL (kode salah %s)', v_code;
    end if;
  exception when others then
    insert into public._uji_security_results values ('S-GEN-rpc-svc', 'GAGAL', 'RPC langsung sebagai service_role ditolak: ' || left(sqlerrm, 100));
    raise notice 'S-GEN-rpc-svc: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
-- Verifikasi kontrol: INSERT kedua sebagai pelanggan harus tetap berhasil.
-- Format {4,} (bukan {4}): lpad 4 digit menghasilkan kode 5 digit bila
-- volume >9999/hari; 4 digit adalah ekspektasi operasional, bukan jaminan.
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    select 'dddddddd-dddd-dddd-dddd-dddddddddd32', '11111111-1111-1111-1111-111111111111', v.id, ps.id,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash'
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
    where v.display_name = 'Mitra Uji Bersih'
      and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
    if (select booking_code ~ '^SWN-[0-9]{8}-[0-9]{4,}$' from public.bookings where id = 'dddddddd-dddd-dddd-dddd-dddddddddd32') then
      insert into public._uji_security_results values ('S-GEN-grant-restore', 'LOLOS', 'INSERT kontrol kedua sebagai pelanggan berhasil + kode otomatis (tanpa grant generator)');
      raise notice 'S-GEN-grant-restore: LOLOS';
    else
      insert into public._uji_security_results values ('S-GEN-grant-restore', 'GAGAL', 'INSERT kontrol berhasil tapi kode tidak berpola SWN-YYYYMMDD-NNNN+');
      raise notice 'S-GEN-grant-restore: GAGAL (kode salah)';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S-GEN-grant-restore', 'GAGAL', 'INSERT kontrol sebagai pelanggan ditolak: ' || left(sqlerrm, 100));
    raise notice 'S-GEN-grant-restore: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S-C1x (P1-C): booking_code eksplisit DITOLAK; kosong tetap dibuatkan ---'
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  -- S-C1x-a: kode eksplisit SWN-<hari>-<N+2> (vektor pelumpuhan seharian).
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method, booking_code)
    select 'dddddddd-dddd-dddd-dddd-dddddddddd10', '11111111-1111-1111-1111-111111111111', v.id, ps.id,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash', 'SWN-20990101-9999'
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
    where v.display_name = 'Mitra Uji Bersih'
      and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
    insert into public._uji_security_results values ('S-C1x-a', 'GAGAL', 'INSERT booking_code eksplisit tidak ditolak');
    raise notice 'S-C1x-a kode eksplisit: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%booking_code dibuat sistem%' then
      insert into public._uji_security_results values ('S-C1x-a', 'LOLOS', 'ditolak trigger assign_booking_code: ' || left(sqlerrm, 80));
      raise notice 'S-C1x-a kode eksplisit: LOLOS (ditolak trigger)';
    else
      insert into public._uji_security_results values ('S-C1x-a', 'GAGAL', 'ditolak tapi bukan oleh trigger kode: ' || left(sqlerrm, 100));
      raise notice 'S-C1x-a kode eksplisit: GAGAL (ditolak bukan oleh trigger: %)', sqlerrm;
    end if;
  end;
  -- S-C1x-b: booking_code = '' tetap diperlakukan "tidak diisi" (kode dibuatkan).
  -- Format {4,}: 4 digit adalah ekspektasi operasional, bukan jaminan
  -- (lpad menghasilkan 5 digit bila volume >9999/hari).
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method, booking_code)
    select 'dddddddd-dddd-dddd-dddd-dddddddddd11', '11111111-1111-1111-1111-111111111111', v.id, ps.id,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash', ''
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
    where v.display_name = 'Mitra Uji Bersih'
      and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
    if (select booking_code ~ '^SWN-[0-9]{8}-[0-9]{4,}$' from public.bookings where id = 'dddddddd-dddd-dddd-dddd-dddddddddd11') then
      insert into public._uji_security_results values ('S-C1x-b', 'LOLOS', 'booking_code='''' -> kode otomatis dibuatkan');
      raise notice 'S-C1x-b kode kosong: LOLOS (kode dibuatkan)';
    else
      insert into public._uji_security_results values ('S-C1x-b', 'GAGAL', 'INSERT berhasil tapi kode tidak berpola SWN-YYYYMMDD-NNNN');
      raise notice 'S-C1x-b kode kosong: GAGAL (kode salah)';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S-C1x-b', 'GAGAL', 'INSERT booking_code='''' ditolak: ' || left(sqlerrm, 100));
    raise notice 'S-C1x-b kode kosong: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S-GEN2 (P1-C): loop retry generator saat ada celah nomor ---'
-- Dua booking baru, hapus yang pertama (celah: count turun 1 sementara kode
-- tertinggi tetap ada) -> booking ketiga HARUS mendapat kode = kode kedua + 1
-- (bukan bertabrakan dengan kode kedua). Pengujian konkurensi dua sesi
-- bersamaan TIDAK dapat dilakukan dalam satu sesi psql ini; yang diuji di
-- sini adalah deterministik loop retry-nya, sementara serialisasi
-- antar-transaksi dijamin advisory lock + backstop unique constraint.
do $$
declare
  v_b text;
  v_c text;
  v_b_seq int;
  v_c_seq int;
begin
  insert into public.bookings
    (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
     service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
  select 'dddddddd-dddd-dddd-dddd-dddddddddd01', '11111111-1111-1111-1111-111111111111', pp.id, ps.id,
    'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash'
  from public.partner_profiles pp
  join public.partner_services ps on ps.partner_id = pp.id
  where pp.user_id = '22222222-2222-2222-2222-222222222222'
    and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
  insert into public.bookings
    (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
     service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
  select 'dddddddd-dddd-dddd-dddd-dddddddddd02', '11111111-1111-1111-1111-111111111111', pp.id, ps.id,
    'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash'
  from public.partner_profiles pp
  join public.partner_services ps on ps.partner_id = pp.id
  where pp.user_id = '22222222-2222-2222-2222-222222222222'
    and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
  select booking_code into v_b from public.bookings where id = 'dddddddd-dddd-dddd-dddd-dddddddddd02';
  delete from public.bookings where id = 'dddddddd-dddd-dddd-dddd-dddddddddd01';
  insert into public.bookings
    (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
     service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
  select 'dddddddd-dddd-dddd-dddd-dddddddddd03', '11111111-1111-1111-1111-111111111111', pp.id, ps.id,
    'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash'
  from public.partner_profiles pp
  join public.partner_services ps on ps.partner_id = pp.id
  where pp.user_id = '22222222-2222-2222-2222-222222222222'
    and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
  select booking_code into v_c from public.bookings where id = 'dddddddd-dddd-dddd-dddd-dddddddddd03';
  v_b_seq := split_part(v_b, '-', 3)::int;
  v_c_seq := split_part(v_c, '-', 3)::int;
  if v_c <> v_b and v_c_seq = v_b_seq + 1 then
    insert into public._uji_security_results values ('S-GEN2', 'LOLOS', format('celah nomor: kode kedua %s, kode ketiga %s (loop retry naik 1, tanpa tabrakan)', v_b, v_c));
    raise notice 'S-GEN2 loop retry celah nomor: LOLOS (%s -> %s)', v_b, v_c;
  else
    insert into public._uji_security_results values ('S-GEN2', 'GAGAL', format('kode kedua=%s, kode ketiga=%s (harap ketiga = kedua + 1)', v_b, v_c));
    raise notice 'S-GEN2 loop retry: GAGAL (kedua=%s ketiga=%s)', v_b, v_c;
  end if;
end $$;

\echo '--- S-D-price (P1-D): manipulasi harga booking DITOLAK ---'
-- Harga layanan mitra uji = 100000, service_fee_default = 0,
-- commission_rate = 0 -> harga benar: 100000/0/100000/0/100000.
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_pid uuid;
  v_psid uuid;
begin
  select v.id, ps.id into v_pid, v_psid
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
   where v.display_name = 'Mitra Uji Bersih'
     and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
  -- S-D-price-a: service_price=0/total_price=0 (lolos CHECK 0001, harus ditolak trigger).
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd21', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 0, 0, 0, 0, 0, 'cash');
    insert into public._uji_security_results values ('S-D-price-a', 'GAGAL', 'service_price=0/total_price=0 tidak ditolak');
    raise notice 'S-D-price-a harga 0: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%harga booking tidak sesuai%' then
      insert into public._uji_security_results values ('S-D-price-a', 'LOLOS', 'ditolak trigger harga: ' || left(sqlerrm, 80));
      raise notice 'S-D-price-a harga 0: LOLOS (ditolak trigger)';
    else
      insert into public._uji_security_results values ('S-D-price-a', 'GAGAL', 'ditolak tapi bukan oleh trigger harga: ' || left(sqlerrm, 100));
      raise notice 'S-D-price-a harga 0: GAGAL (ditolak bukan oleh trigger: %)', sqlerrm;
    end if;
  end;
  -- S-D-price-b: service_price salah (99999), total konsisten dengan nilai salah.
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd22', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 99999, 0, 99999, 0, 99999, 'cash');
    insert into public._uji_security_results values ('S-D-price-b', 'GAGAL', 'service_price=99999 tidak ditolak');
    raise notice 'S-D-price-b harga salah: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%harga booking tidak sesuai%' then
      insert into public._uji_security_results values ('S-D-price-b', 'LOLOS', 'ditolak trigger harga');
      raise notice 'S-D-price-b harga salah: LOLOS (ditolak trigger)';
    else
      insert into public._uji_security_results values ('S-D-price-b', 'GAGAL', 'ditolak tapi bukan oleh trigger harga: ' || left(sqlerrm, 100));
      raise notice 'S-D-price-b harga salah: GAGAL (ditolak bukan oleh trigger: %)', sqlerrm;
    end if;
  end;
  -- S-D-price-c: service_price benar tapi total_price salah (99999).
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd23', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 99999, 0, 99999, 'cash');
    insert into public._uji_security_results values ('S-D-price-c', 'GAGAL', 'total_price=99999 tidak ditolak');
    raise notice 'S-D-price-c total salah: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%harga booking tidak sesuai%' then
      insert into public._uji_security_results values ('S-D-price-c', 'LOLOS', 'ditolak trigger harga');
      raise notice 'S-D-price-c total salah: LOLOS (ditolak trigger)';
    else
      insert into public._uji_security_results values ('S-D-price-c', 'GAGAL', 'ditolak tapi bukan oleh trigger harga: ' || left(sqlerrm, 100));
      raise notice 'S-D-price-c total salah: GAGAL (ditolak bukan oleh trigger: %)', sqlerrm;
    end if;
  end;
  -- S-D-price-d: komisi dipalsukan (commission_amount=5000, partner_amount=95000).
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd24', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 5000, 95000, 'cash');
    insert into public._uji_security_results values ('S-D-price-d', 'GAGAL', 'commission_amount=5000 tidak ditolak');
    raise notice 'S-D-price-d komisi palsu: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%harga booking tidak sesuai%' then
      insert into public._uji_security_results values ('S-D-price-d', 'LOLOS', 'ditolak trigger harga');
      raise notice 'S-D-price-d komisi palsu: LOLOS (ditolak trigger)';
    else
      insert into public._uji_security_results values ('S-D-price-d', 'GAGAL', 'ditolak tapi bukan oleh trigger harga: ' || left(sqlerrm, 100));
      raise notice 'S-D-price-d komisi palsu: GAGAL (ditolak bukan oleh trigger: %)', sqlerrm;
    end if;
  end;
  -- S-D-price-e (kontrol): harga benar HARUS lolos.
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd25', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash');
    if (select status = 'pending' from public.bookings where id = 'dddddddd-dddd-dddd-dddd-dddddddddd25') then
      insert into public._uji_security_results values ('S-D-price-e', 'LOLOS', 'harga benar (100000/0/100000/0/100000) diterima');
      raise notice 'S-D-price-e harga benar: LOLOS';
    else
      insert into public._uji_security_results values ('S-D-price-e', 'GAGAL', 'INSERT berhasil tapi status bukan pending');
      raise notice 'S-D-price-e harga benar: GAGAL';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S-D-price-e', 'GAGAL', 'harga benar ditolak: ' || left(sqlerrm, 100));
    raise notice 'S-D-price-e harga benar: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S-A3-schema: hak CREATE skema public + TEMPORARY database (K14) ---'
do $$
declare
  v_create boolean := has_schema_privilege('anon', 'public', 'CREATE');
  v_temp boolean := has_database_privilege('anon', current_database(), 'TEMPORARY');
begin
  insert into public._uji_security_results values ('S-A3-schema',
    case when not v_create and v_temp then 'LOLOS' else 'GAGAL' end,
    format('anon CREATE di public=%s (harap false), TEMPORARY=%s (harap true)', v_create, v_temp));
  raise notice 'S-A3-schema anon CREATE public=%, TEMPORARY=% (harap false/true)', v_create, v_temp;
end $$;

\echo '--- S14: flag internal tidak bertahan antar-transaksi ---'
begin;
select set_config('sewaan.internal_update', 'true', true);
do $$
begin
  if public.is_internal() then
    insert into public._uji_security_results values ('S14a', 'LOLOS', 'flag true terbaca dalam transaksi');
    raise notice 'S14a flag hidup dalam transaksi: LOLOS';
  else
    insert into public._uji_security_results values ('S14a', 'GAGAL', 'flag true tidak terbaca dalam transaksi');
    raise notice 'S14a flag dalam transaksi: GAGAL';
  end if;
end $$;
commit;
do $$
begin
  if not public.is_internal() then
    insert into public._uji_security_results values ('S14', 'LOLOS', 'is_internal()=false setelah COMMIT (flag mati)');
    raise notice 'S14 flag mati setelah COMMIT: LOLOS';
  else
    insert into public._uji_security_results values ('S14', 'GAGAL', 'flag masih true setelah COMMIT');
    raise notice 'S14 flag mati setelah COMMIT: GAGAL';
  end if;
end $$;
-- Autocommit: set_config dalam statement sendiri mati di akhir statement.
select set_config('sewaan.internal_update', 'true', true);
do $$
begin
  if not public.is_internal() then
    insert into public._uji_security_results values ('S14b', 'LOLOS', 'is_internal()=false setelah statement autocommit (flag mati)');
    raise notice 'S14b flag mati setelah autocommit: LOLOS';
  else
    insert into public._uji_security_results values ('S14b', 'GAGAL', 'flag masih true setelah autocommit');
    raise notice 'S14b flag mati setelah autocommit: GAGAL';
  end if;
end $$;

\echo '--- S8/S8b/S8c/S8d/S-C1: partner_profiles_public ---'
-- S8: tabel dasar hanya owner + admin.
set session authorization anon;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"anon"}', false);
do $$
declare v_n int;
begin
  select count(*) into v_n from public.partner_profiles;
  if v_n = 0 then
    insert into public._uji_security_results values ('S8a', 'LOLOS', 'anon: 0 baris dari tabel dasar partner_profiles');
    raise notice 'S8a anon tabel dasar: LOLOS (0 baris)';
  else
    insert into public._uji_security_results values ('S8a', 'GAGAL', format('anon melihat %s baris tabel dasar', v_n));
    raise notice 'S8a anon tabel dasar: GAGAL (%s baris)', v_n;
  end if;
  -- (P2 — 5 Des 2026) S8b dibatasi ke fixture file ini (bukan hitung
  -- eksak seluruh view): mitra fixture verified 'Mitra Uji Bersih' HARUS
  -- terlihat tepat 1x, dan TIDAK ADA baris pending di view. Penambahan
  -- mitra verified lain di masa depan tidak lagi memecahkan uji ini tanpa
  -- regresi nyata; kontrol non-vacuous tetap: fixture harus ada + filter
  -- verified harus bekerja.
  select count(*) into v_n from public.partner_profiles_public where display_name = 'Mitra Uji Bersih';
  if v_n = 1 and not exists (select 1 from public.partner_profiles_public where verification_status = 'pending') then
    insert into public._uji_security_results values ('S8b', 'LOLOS', 'anon: mitra fixture verified terlihat 1x; 0 baris pending di view');
    raise notice 'S8b anon view: LOLOS (fixture verified 1x, pending 0)';
  else
    insert into public._uji_security_results values ('S8b', 'GAGAL', format('anon: fixture verified=%s (harap 1), pending=%s (harap 0)', v_n, (select count(*) from public.partner_profiles_public where verification_status = 'pending')));
    raise notice 'S8b anon view: GAGAL (fixture=%s)', v_n;
  end if;
end $$;
reset session authorization;
set session authorization authenticated;
select set_config('sewaan.test_uid', '44444444-4444-4444-4444-444444444444', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare v_n int;
begin
  select count(*) into v_n from public.partner_profiles;
  if v_n = 0 then
    insert into public._uji_security_results values ('S8c', 'LOLOS', 'authenticated non-mitra: 0 baris tabel dasar');
    raise notice 'S8c authenticated non-mitra tabel dasar: LOLOS (0 baris)';
  else
    insert into public._uji_security_results values ('S8c', 'GAGAL', format('authenticated non-mitra melihat %s baris', v_n));
    raise notice 'S8c authenticated non-mitra tabel dasar: GAGAL (%s baris)', v_n;
  end if;
end $$;
-- Pemilik mitra (PARTNER2, pending) melihat barisnya sendiri di tabel dasar.
select set_config('sewaan.test_uid', '55555555-5555-5555-5555-555555555555', false);
do $$
declare v_n int;
begin
  select count(*) into v_n from public.partner_profiles;
  if v_n = 1 then
    insert into public._uji_security_results values ('S8e', 'LOLOS', 'pemilik mitra: 1 baris (miliknya sendiri) di tabel dasar');
    raise notice 'S8e pemilik mitra tabel dasar: LOLOS (1 baris)';
  else
    insert into public._uji_security_results values ('S8e', 'GAGAL', format('pemilik mitra melihat %s baris (harap 1)', v_n));
    raise notice 'S8e pemilik mitra tabel dasar: GAGAL (%s baris)', v_n;
  end if;
end $$;
reset session authorization;
-- Admin melihat semua baris tabel dasar.
select set_config('sewaan.test_uid', '33333333-3333-3333-3333-333333333333', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare v_n int;
begin
  select count(*) into v_n from public.partner_profiles;
  if v_n >= 2 then
    insert into public._uji_security_results values ('S8f', 'LOLOS', format('admin: %s baris tabel dasar (semua mitra)', v_n));
    raise notice 'S8f admin tabel dasar: LOLOS (%s baris)', v_n;
  else
    insert into public._uji_security_results values ('S8f', 'GAGAL', format('admin hanya melihat %s baris', v_n));
    raise notice 'S8f admin tabel dasar: GAGAL (%s baris)', v_n;
  end if;
end $$;
-- S8d: KOLOM OUTPUT view tanpa kolom privat + filter verified di definisi.
-- (Definisi view BOLEH menyebut base_lat/base_lng — dipakai round() untuk
-- lat_public/lng_public; yang dilarang adalah kolom itu menjadi output.)
do $$
declare
  v_def text := pg_get_viewdef('public.partner_profiles_public');
  v_bad int;
  v_lat numeric;
  v_lng numeric;
begin
  select count(*) into v_bad from information_schema.columns
   where table_schema = 'public' and table_name = 'partner_profiles_public'
     and column_name in ('base_lat', 'base_lng', 'verification_note', 'verified_by', 'user_id');
  if v_bad = 0 and v_def like '%verification_status = ''verified''%' then
    insert into public._uji_security_results values ('S8d', 'LOLOS', 'kolom output view tanpa base_lat/base_lng/verification_note/verified_by/user_id; filter verified ada di definisi');
    raise notice 'S8d kolom output view tanpa kolom privat: LOLOS';
  else
    insert into public._uji_security_results values ('S8d', 'GAGAL', format('kolom privat di output=%s; filter verified di definisi=%s', v_bad, v_def like '%verified%'));
    raise notice 'S8d kolom output view: GAGAL';
  end if;
  select lat_public, lng_public into v_lat, v_lng
    from public.partner_profiles_public
   where display_name = 'Mitra Uji Bersih';
  if v_lat = -6.15 and v_lng = 106.63 then
    insert into public._uji_security_results values ('S8g', 'LOLOS', 'koordinat publik dibulatkan 2 desimal (-6.15, 106.63) dari (-6.1541, 106.6291)');
    raise notice 'S8g koordinat bulat 2 desimal: LOLOS (-6.15, 106.63)';
  else
    insert into public._uji_security_results values ('S8g', 'GAGAL', format('koordinat publik (%s, %s), harap (-6.15, 106.63)', v_lat, v_lng));
    raise notice 'S8g koordinat bulat: GAGAL (%s, %s)', v_lat, v_lng;
  end if;
end $$;
-- S-C1-force: FORCE RLS tetap OFF untuk partner_profiles.
do $$
begin
  if (select not relforcerowsecurity from pg_class where relname = 'partner_profiles') then
    insert into public._uji_security_results values ('S-C1-force', 'LOLOS', 'relforcerowsecurity=false untuk partner_profiles');
    raise notice 'S-C1-force FORCE RLS off: LOLOS';
  else
    insert into public._uji_security_results values ('S-C1-force', 'GAGAL', 'FORCE RLS aktif untuk partner_profiles (view akan rusak)');
    raise notice 'S-C1-force: GAGAL';
  end if;
end $$;
-- S-C1-verified-filter: predikat pending pada view tetap kosong.
-- (P2 — 5 Des 2026) Nama lama 'S-C1-barrier' menyesatkan: yang dibuktikan
-- di sini adalah FILTER verification_status='verified' pada definisi view,
-- BUKAN semantik security_barrier (view ini sengaja BUKAN security
-- barrier — predikat pemanggil tetap didorong ke view; yang dijaga adalah
-- filter verified di definisi + FORCE RLS off di S-C1-force).
do $$
declare v_n int;
begin
  select count(*) into v_n from public.partner_profiles_public where verification_status = 'pending';
  if v_n = 0 then
    insert into public._uji_security_results values ('S-C1-verified-filter', 'LOLOS', 'WHERE verification_status=pending pada view: 0 baris');
    raise notice 'S-C1-verified-filter filter verified: LOLOS (0 baris pending)';
  else
    insert into public._uji_security_results values ('S-C1-verified-filter', 'GAGAL', format('%s baris pending lolos view', v_n));
    raise notice 'S-C1-verified-filter: GAGAL (%s baris)', v_n;
  end if;
end $$;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S13: pencarian mitra tetap berfungsi (policy via view) ---'
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare v_n int;
begin
  select count(*) into v_n from public.partner_services;
  if v_n >= 1 then
    insert into public._uji_security_results values ('S13', 'LOLOS', format('pelanggan melihat %s layanan mitra terverifikasi', v_n));
    raise notice 'S13 pencarian mitra (partner_services terlihat): LOLOS (%s layanan)', v_n;
  else
    insert into public._uji_security_results values ('S13', 'GAGAL', 'pelanggan tidak melihat layanan mitra terverifikasi (regresi C1?)');
    raise notice 'S13 pencarian mitra: GAGAL (0 layanan)';
  end if;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S9: pembayaran manual — allowlist + validasi D3 ---'
-- Fixture tambahan (sebagai postgres): payment kedua di booking yang sama
-- (untuk uji anti-pakai-ulang) + file booking ...7 di bucket benar/salah.
insert into public.payments
  (id, booking_id, method, status, amount, gateway, idempotency_key)
values ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb8', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa6', 'bank_transfer', 'unpaid', 100000, 'manual', 'sec-pay-a2')
on conflict (id) do nothing;
insert into storage.objects (bucket_id, name, owner, owner_id) values
  ('payment_proofs', '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa7.jpg',
   '44444444-4444-4444-4444-444444444444', '44444444-4444-4444-4444-444444444444'),
  ('avatars', '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa7.jpg',
   '44444444-4444-4444-4444-444444444444', '44444444-4444-4444-4444-444444444444')
on conflict do nothing;

set session authorization authenticated;
select set_config('sewaan.test_uid', '44444444-4444-4444-4444-444444444444', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_path text := '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa6.jpg';
begin
  -- S9a: bukti VALID (file sendiri, format benar, bank_transfer, unpaid).
  begin
    update public.payments set proof_storage_path = v_path where idempotency_key = 'sec-pay-a';
    if (select proof_storage_path from public.payments where idempotency_key = 'sec-pay-a') = v_path then
      insert into public._uji_security_results values ('S9a', 'LOLOS', 'bukti valid milik sendiri diterima');
      raise notice 'S9a bukti valid: LOLOS';
    else
      insert into public._uji_security_results values ('S9a', 'GAGAL', 'update tidak error tapi path tidak tersimpan');
      raise notice 'S9a bukti valid: GAGAL';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S9a', 'GAGAL', 'bukti valid ditolak: ' || left(sqlerrm, 100));
    raise notice 'S9a bukti valid: GAGAL (ditolak: %)', sqlerrm;
  end;
  -- S9b: file MILIK ORANG LAIN (prefix UID CUST1, file milik CUST1).
  begin
    update public.payments set proof_storage_path = '11111111-1111-1111-1111-111111111111/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa6.jpg'
      where idempotency_key = 'sec-pay-b';
    insert into public._uji_security_results values ('S9b', 'GAGAL', 'bukti milik orang lain tidak ditolak');
    raise notice 'S9b bukti milik orang lain: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2) Atribusi: prefix UID != auth.uid() -> guard D3(c)
    -- 'path bukti tidak valid' (0008 §4); BUKAN cek (e) file-hilang.
    if sqlerrm like '%path bukti tidak valid%' then
      insert into public._uji_security_results values ('S9b', 'LOLOS', 'ditolak D3(c): ' || left(sqlerrm, 100));
      raise notice 'S9b bukti milik orang lain: LOLOS (ditolak D3(c): %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S9b', 'GAGAL', 'ditolak tapi bukan oleh D3(c): ' || left(sqlerrm, 100));
      raise notice 'S9b bukti milik orang lain: GAGAL (ditolak bukan oleh D3(c): %)', sqlerrm;
    end if;
  end;
  -- S9c: path mengandung '..'.
  begin
    update public.payments set proof_storage_path = '44444444-4444-4444-4444-444444444444/../aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa7.jpg'
      where idempotency_key = 'sec-pay-b';
    insert into public._uji_security_results values ('S9c', 'GAGAL', 'path .. tidak ditolak');
    raise notice 'S9c path ..: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2) Atribusi: '..' -> guard D3(a) 'path bukti tidak valid'.
    if sqlerrm like '%path bukti tidak valid%' then
      insert into public._uji_security_results values ('S9c', 'LOLOS', 'ditolak D3(a): ' || left(sqlerrm, 100));
      raise notice 'S9c path ..: LOLOS (ditolak D3(a): %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S9c', 'GAGAL', 'ditolak tapi bukan oleh D3(a): ' || left(sqlerrm, 100));
      raise notice 'S9c path ..: GAGAL (ditolak bukan oleh D3(a): %)', sqlerrm;
    end if;
  end;
  -- S9d: PENOMORAN (P2 — 5 Des 2026). ID 'S9d' SENGAJA tidak dipakai
  -- sebagai baris hasil tersendiri: uji bucket-salah yang direncanakan
  -- sebagai S9d dilaksanakan sebagai 'S9d3' di bawah (butuh fixture
  -- payment + file yang disiapkan di luar DO block ini), sementara
  -- 'S9d2' adalah langkah persiapan fixture, bukan uji. ID lain tidak
  -- diubah agar rujukan yang sudah ada (laporan/audit) tetap berlaku.
  -- Di sini tidak ada aksi — PAY_B tetap NULL.
end $$;
-- S9d2: siapkan file yang HANYA ada di bucket avatars untuk booking ...8
-- (uji bucket salah dilakukan di S9d3 di bawah).
reset session authorization;
insert into storage.objects (bucket_id, name, owner, owner_id) values
  ('avatars', '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa8.jpg',
   '44444444-4444-4444-4444-444444444444', '44444444-4444-4444-4444-444444444444')
on conflict do nothing;
set session authorization authenticated;
select set_config('sewaan.test_uid', '44444444-4444-4444-4444-444444444444', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  -- S9e: prefix UID tidak cocok (file owner_id=CUST2, prefix=CUST1).
  begin
    update public.payments set proof_storage_path = '11111111-1111-1111-1111-111111111111/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa7.jpg'
      where idempotency_key = 'sec-pay-b';
    insert into public._uji_security_results values ('S9e', 'GAGAL', 'prefix UID tidak cocok tidak ditolak');
    raise notice 'S9e prefix UID tidak cocok: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2) Atribusi: prefix UID != auth.uid() -> guard D3(c)
    -- 'path bukti tidak valid' (file-nya milik pemanggil, tapi prefix salah).
    if sqlerrm like '%path bukti tidak valid%' then
      insert into public._uji_security_results values ('S9e', 'LOLOS', 'ditolak D3(c): ' || left(sqlerrm, 100));
      raise notice 'S9e prefix UID tidak cocok: LOLOS (ditolak D3(c): %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S9e', 'GAGAL', 'ditolak tapi bukan oleh D3(c): ' || left(sqlerrm, 100));
      raise notice 'S9e prefix UID tidak cocok: GAGAL (ditolak bukan oleh D3(c): %)', sqlerrm;
    end if;
  end;
  -- S9g: path SUDAH DIPAKAI pembayaran lain (PAY_A) pada booking yang sama.
  begin
    update public.payments set proof_storage_path = '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa6.jpg'
      where idempotency_key = 'sec-pay-a2';
    insert into public._uji_security_results values ('S9g', 'GAGAL', 'path dipakai pembayaran lain tidak ditolak');
    raise notice 'S9g anti-pakai-ulang: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2) Atribusi: path sudah dipakai payment lain -> guard D3(f)
    -- 'file bukti sudah dipakai pembayaran lain'.
    if sqlerrm like '%file bukti sudah dipakai pembayaran lain%' then
      insert into public._uji_security_results values ('S9g', 'LOLOS', 'ditolak D3(f): ' || left(sqlerrm, 100));
      raise notice 'S9g anti-pakai-ulang: LOLOS (ditolak D3(f): %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S9g', 'GAGAL', 'ditolak tapi bukan oleh D3(f): ' || left(sqlerrm, 100));
      raise notice 'S9g anti-pakai-ulang: GAGAL (ditolak bukan oleh D3(f): %)', sqlerrm;
    end if;
  end;
  -- S9f: bukti valid untuk PAY_B, lalu dihapus (NULL diizinkan).
  begin
    update public.payments set proof_storage_path = '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa7.jpg'
      where idempotency_key = 'sec-pay-b';
    update public.payments set proof_storage_path = null where idempotency_key = 'sec-pay-b';
    if (select proof_storage_path from public.payments where idempotency_key = 'sec-pay-b') is null then
      insert into public._uji_security_results values ('S9f', 'LOLOS', 'bukti valid diterima lalu NULL diizinkan');
      raise notice 'S9f bukti valid + NULL: LOLOS';
    else
      insert into public._uji_security_results values ('S9f', 'GAGAL', 'NULL tidak tersimpan');
      raise notice 'S9f: GAGAL';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S9f', 'GAGAL', 'bukti valid/NULL ditolak: ' || left(sqlerrm, 100));
    raise notice 'S9f: GAGAL (ditolak: %)', sqlerrm;
  end;
  -- S9h: ekstensi tidak diizinkan (.pdf).
  begin
    update public.payments set proof_storage_path = '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa7.pdf'
      where idempotency_key = 'sec-pay-b';
    insert into public._uji_security_results values ('S9h', 'GAGAL', 'ekstensi .pdf tidak ditolak');
    raise notice 'S9h ekstensi .pdf: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2) Atribusi: ekstensi .pdf -> guard D3(d) 'path bukti tidak valid'.
    if sqlerrm like '%path bukti tidak valid%' then
      insert into public._uji_security_results values ('S9h', 'LOLOS', 'ditolak D3(d): ' || left(sqlerrm, 100));
      raise notice 'S9h ekstensi .pdf: LOLOS (ditolak D3(d): %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S9h', 'GAGAL', 'ditolak tapi bukan oleh D3(d): ' || left(sqlerrm, 100));
      raise notice 'S9h ekstensi .pdf: GAGAL (ditolak bukan oleh D3(d): %)', sqlerrm;
    end if;
  end;
  -- S9i: allowlist — ubah amount dan status HARUS ditolak.
  begin
    update public.payments set amount = 99999 where idempotency_key = 'sec-pay-b';
    insert into public._uji_security_results values ('S9i-amount', 'GAGAL', 'ubah amount tidak ditolak');
    raise notice 'S9i ubah amount: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2) Atribusi: ubah amount -> guard D1 allowlist
    -- 'pelanggan hanya boleh mengubah bukti transfer'.
    if sqlerrm like '%hanya boleh mengubah bukti transfer%' then
      insert into public._uji_security_results values ('S9i-amount', 'LOLOS', 'ditolak allowlist D1: ' || left(sqlerrm, 100));
      raise notice 'S9i ubah amount: LOLOS (ditolak allowlist: %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S9i-amount', 'GAGAL', 'ditolak tapi bukan oleh allowlist D1: ' || left(sqlerrm, 100));
      raise notice 'S9i ubah amount: GAGAL (ditolak bukan oleh allowlist: %)', sqlerrm;
    end if;
  end;
  begin
    update public.payments set status = 'paid' where idempotency_key = 'sec-pay-b';
    insert into public._uji_security_results values ('S9i-status', 'GAGAL', 'ubah status tidak ditolak');
    raise notice 'S9i ubah status: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2) Atribusi: ubah status -> guard D1 allowlist
    -- 'pelanggan hanya boleh mengubah bukti transfer'.
    if sqlerrm like '%hanya boleh mengubah bukti transfer%' then
      insert into public._uji_security_results values ('S9i-status', 'LOLOS', 'ditolak allowlist D1: ' || left(sqlerrm, 100));
      raise notice 'S9i ubah status: LOLOS (ditolak allowlist: %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S9i-status', 'GAGAL', 'ditolak tapi bukan oleh allowlist D1: ' || left(sqlerrm, 100));
      raise notice 'S9i ubah status: GAGAL (ditolak bukan oleh allowlist: %)', sqlerrm;
    end if;
  end;
  -- S9j: D2 — payment CASH tidak bisa dilampiri bukti (policy: 0 baris).
  declare
    v_n int;
  begin
    update public.payments set proof_storage_path = '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa8.jpg'
      where idempotency_key = 'sec-pay-cash';
    get diagnostics v_n = row_count;
    if v_n = 0 and (select proof_storage_path from public.payments where idempotency_key = 'sec-pay-cash') is null then
      insert into public._uji_security_results values ('S9j', 'LOLOS', 'D2: UPDATE payment cash menghasilkan 0 baris, proof tetap NULL');
      raise notice 'S9j D2 payment cash: LOLOS (0 baris diubah)';
    else
      insert into public._uji_security_results values ('S9j', 'GAGAL', format('D2: %s baris diubah', v_n));
      raise notice 'S9j D2 payment cash: GAGAL (%s baris diubah)', v_n;
    end if;
  end;
  -- S9k: payment bank_transfer yang SUDAH paid tidak bisa diubah buktinya.
  begin
    update public.payments set proof_storage_path = '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa9.jpg'
      where idempotency_key = 'sec-pay-paid';
    insert into public._uji_security_results values ('S9k', 'GAGAL', 'ubah bukti payment paid tidak ditolak');
    raise notice 'S9k ubah bukti payment paid: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2) Atribusi: payment sudah paid -> guard
    -- 'bukti hanya bisa dilampirkan sebelum pembayaran dikonfirmasi'.
    if sqlerrm like '%bukti hanya bisa dilampirkan sebelum pembayaran dikonfirmasi%' then
      insert into public._uji_security_results values ('S9k', 'LOLOS', 'ditolak guard status: ' || left(sqlerrm, 100));
      raise notice 'S9k ubah bukti payment paid: LOLOS (ditolak guard status: %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S9k', 'GAGAL', 'ditolak tapi bukan oleh guard status: ' || left(sqlerrm, 100));
      raise notice 'S9k ubah bukti payment paid: GAGAL (ditolak bukan oleh guard status: %)', sqlerrm;
    end if;
  end;
end $$;
reset session authorization;
-- S9d3: payment bank_transfer untuk booking ...8 (sebagai postgres),
-- lalu sebagai CUST2 lampirkan path yang HANYA ada di bucket avatars.
insert into public.payments
  (id, booking_id, method, status, amount, gateway, idempotency_key)
values ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbb9', 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa8', 'bank_transfer', 'unpaid', 100000, 'manual', 'sec-pay-d3')
on conflict (id) do nothing;
set session authorization authenticated;
select set_config('sewaan.test_uid', '44444444-4444-4444-4444-444444444444', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  begin
    update public.payments set proof_storage_path = '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa8.jpg'
      where idempotency_key = 'sec-pay-d3';
    insert into public._uji_security_results values ('S9d3', 'GAGAL', 'file di bucket salah (avatars) tidak ditolak');
    raise notice 'S9d3 bucket salah: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2) Atribusi: file hanya ada di bucket avatars -> guard D3(e)
    -- 'file bukti tidak ditemukan atau bukan milik Anda'.
    if sqlerrm like '%file bukti tidak ditemukan atau bukan milik Anda%' then
      insert into public._uji_security_results values ('S9d3', 'LOLOS', 'ditolak D3(e): ' || left(sqlerrm, 100));
      raise notice 'S9d3 bucket salah: LOLOS (ditolak D3(e): %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S9d3', 'GAGAL', 'ditolak tapi bukan oleh D3(e): ' || left(sqlerrm, 100));
      raise notice 'S9d3 bucket salah: GAGAL (ditolak bukan oleh D3(e): %)', sqlerrm;
    end if;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S9-admin (P1-E): admin TIDAK boleh ubah payment langsung; service_role tetap lolos ---'
-- Booking + payment milik ADMIN (3333...) sebagai pelanggan, agar policy
-- payments_update_proof lolos untuk admin dan yang diuji benar-benar guard
-- (bukan policy). File bukti admin disiapkan agar kontrol lampiran valid
-- juga dapat diuji.
insert into public.bookings
  (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
   service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
select 'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee1', '33333333-3333-3333-3333-333333333333', pp.id, ps.id,
  'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash'
from public.partner_profiles pp
join public.partner_services ps on ps.partner_id = pp.id
where pp.user_id = '22222222-2222-2222-2222-222222222222'
  and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji')
on conflict (id) do nothing;
insert into public.payments
  (id, booking_id, method, status, amount, gateway, idempotency_key)
values ('ffffffff-ffff-ffff-ffff-fffffffffff1', 'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee1', 'bank_transfer', 'unpaid', 100000, 'manual', 'sec-pay-admin')
on conflict (id) do nothing;
insert into storage.objects (bucket_id, name, owner, owner_id) values
  ('payment_proofs', '33333333-3333-3333-3333-333333333333/eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee1.jpg',
   '33333333-3333-3333-3333-333333333333', '33333333-3333-3333-3333-333333333333')
on conflict do nothing;
set session authorization authenticated;
select set_config('sewaan.test_uid', '33333333-3333-3333-3333-333333333333', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  -- S9-admin-a: admin ubah status payment miliknya LANGSUNG -> HARUS DITOLAK.
  begin
    update public.payments set status = 'paid' where idempotency_key = 'sec-pay-admin';
    insert into public._uji_security_results values ('S9-admin-a', 'GAGAL', 'admin ubah status payment langsung tidak ditolak');
    raise notice 'S9-admin-a admin ubah status langsung: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%hanya boleh mengubah bukti transfer%' then
      insert into public._uji_security_results values ('S9-admin-a', 'LOLOS', 'ditolak guard allowlist (bypass admin dihapus): ' || left(sqlerrm, 60));
      raise notice 'S9-admin-a admin ubah status langsung: LOLOS (ditolak guard)';
    else
      insert into public._uji_security_results values ('S9-admin-a', 'GAGAL', 'ditolak tapi bukan oleh guard allowlist: ' || left(sqlerrm, 100));
      raise notice 'S9-admin-a admin ubah status: GAGAL (ditolak bukan oleh guard: %)', sqlerrm;
    end if;
  end;
  -- S9-admin-b: admin ubah amount payment miliknya LANGSUNG -> HARUS DITOLAK.
  begin
    update public.payments set amount = 1 where idempotency_key = 'sec-pay-admin';
    insert into public._uji_security_results values ('S9-admin-b', 'GAGAL', 'admin ubah amount payment langsung tidak ditolak');
    raise notice 'S9-admin-b admin ubah amount langsung: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%hanya boleh mengubah bukti transfer%' then
      insert into public._uji_security_results values ('S9-admin-b', 'LOLOS', 'ditolak guard allowlist');
      raise notice 'S9-admin-b admin ubah amount langsung: LOLOS (ditolak guard)';
    else
      insert into public._uji_security_results values ('S9-admin-b', 'GAGAL', 'ditolak tapi bukan oleh guard allowlist: ' || left(sqlerrm, 100));
      raise notice 'S9-admin-b admin ubah amount: GAGAL (ditolak bukan oleh guard: %)', sqlerrm;
    end if;
  end;
  -- S9-admin-c (kontrol): admin melampirkan bukti VALID pada payment miliknya
  -- tetap BOLEH (allowlist mengizinkan proof_storage_path).
  begin
    update public.payments set proof_storage_path = '33333333-3333-3333-3333-333333333333/eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee1.jpg'
      where idempotency_key = 'sec-pay-admin';
    if (select proof_storage_path from public.payments where idempotency_key = 'sec-pay-admin')
       = '33333333-3333-3333-3333-333333333333/eeeeeeee-eeee-eeee-eeee-eeeeeeeeeee1.jpg' then
      insert into public._uji_security_results values ('S9-admin-c', 'LOLOS', 'admin lampirkan bukti valid pada payment miliknya tetap boleh');
      raise notice 'S9-admin-c admin lampirkan bukti: LOLOS';
    else
      insert into public._uji_security_results values ('S9-admin-c', 'GAGAL', 'tidak error tapi path tidak tersimpan');
      raise notice 'S9-admin-c admin lampirkan bukti: GAGAL';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S9-admin-c', 'GAGAL', 'admin lampirkan bukti valid ditolak: ' || left(sqlerrm, 100));
    raise notice 'S9-admin-c admin lampirkan bukti: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S9m (P3-d): updated_at tersegarkan pada update yang lolos guard ---'
set session authorization authenticated;
select set_config('sewaan.test_uid', '44444444-4444-4444-4444-444444444444', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_old timestamptz;
begin
  -- updated_at lama dibaca tepat sebelum lampiran; bandingkan dengan nilai
  -- setelah lampiran bukti yang lolos guard.
  select updated_at into v_old from public.payments where idempotency_key = 'sec-pay-b';
  update public.payments set proof_storage_path = '44444444-4444-4444-4444-444444444444/aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa7.jpg'
    where idempotency_key = 'sec-pay-b';
  if (select updated_at from public.payments where idempotency_key = 'sec-pay-b') > v_old then
    insert into public._uji_security_results values ('S9m', 'LOLOS', 'updated_at tersegarkan setelah lampiran bukti lolos guard');
    raise notice 'S9m updated_at tersegarkan: LOLOS';
  else
    insert into public._uji_security_results values ('S9m', 'GAGAL', 'updated_at tidak berubah setelah lampiran bukti');
    raise notice 'S9m updated_at: GAGAL';
  end if;
exception when others then
  insert into public._uji_security_results values ('S9m', 'GAGAL', 'lampiran bukti ditolak: ' || left(sqlerrm, 100));
  raise notice 'S9m: GAGAL (ditolak: %)', sqlerrm;
end $$;
reset session authorization;
-- Definisi guard menangani updated_at eksplisit (tidak bergantung urutan trigger).
do $$
begin
  if (select prosrc from pg_proc where proname = 'guard_payments_proof_update') like '%new.updated_at := now()%' then
    insert into public._uji_security_results values ('S9m-def', 'LOLOS', 'guard_payments_proof_update menangani updated_at eksplisit');
    raise notice 'S9m-def guard kelola updated_at: LOLOS';
  else
    insert into public._uji_security_results values ('S9m-def', 'GAGAL', 'guard tidak mengandung penugasan updated_at eksplisit');
    raise notice 'S9m-def: GAGAL';
  end if;
end $$;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S-D3-storage: policy storage owner_id ---'
set session authorization authenticated;
select set_config('sewaan.test_uid', '44444444-4444-4444-4444-444444444444', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare v_n int;
begin
  -- INSERT file sendiri (owner_id = uid sendiri) -> LOLOS.
  begin
    insert into storage.objects (bucket_id, name, owner_id)
      values ('payment_proofs', '44444444-4444-4444-4444-444444444444/d3-test.jpg', '44444444-4444-4444-4444-444444444444');
    insert into public._uji_security_results values ('S-D3-storage-a', 'LOLOS', 'INSERT storage payment_proofs sebagai pemilik berhasil');
    raise notice 'S-D3-storage-a INSERT milik sendiri: LOLOS';
  exception when others then
    insert into public._uji_security_results values ('S-D3-storage-a', 'GAGAL', 'INSERT milik sendiri ditolak: ' || left(sqlerrm, 100));
    raise notice 'S-D3-storage-a INSERT milik sendiri: GAGAL (ditolak: %)', sqlerrm;
  end;
  -- INSERT file atas nama orang lain -> GAGAL.
  begin
    insert into storage.objects (bucket_id, name, owner_id)
      values ('payment_proofs', '11111111-1111-1111-1111-111111111111/d3-jahat.jpg', '11111111-1111-1111-1111-111111111111');
    insert into public._uji_security_results values ('S-D3-storage-b', 'GAGAL', 'INSERT atas nama orang lain tidak ditolak');
    raise notice 'S-D3-storage-b INSERT orang lain: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2 — 5 Des 2026) Atribusi: penolakan HARUS dari policy RLS storage
    -- (42501 + 'row-level security policy'), dibuktikan probing pola sama.
    if sqlstate = '42501' and sqlerrm like '%row-level security policy%' then
      insert into public._uji_security_results values ('S-D3-storage-b', 'LOLOS', 'ditolak RLS storage: ' || left(sqlerrm, 100));
      raise notice 'S-D3-storage-b INSERT orang lain: LOLOS (ditolak RLS: %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S-D3-storage-b', 'GAGAL', 'ditolak tapi bukan oleh RLS storage: ' || left(sqlerrm, 100));
      raise notice 'S-D3-storage-b INSERT orang lain: GAGAL (ditolak bukan oleh RLS: %)', sqlerrm;
    end if;
  end;
  -- SELECT file milik orang lain -> 0 baris.
  select count(*) into v_n from storage.objects
    where bucket_id = 'payment_proofs' and owner_id = '11111111-1111-1111-1111-111111111111';
  if v_n = 0 then
    insert into public._uji_security_results values ('S-D3-storage-c', 'LOLOS', 'SELECT file milik orang lain: 0 baris');
    raise notice 'S-D3-storage-c SELECT orang lain: LOLOS (0 baris)';
  else
    insert into public._uji_security_results values ('S-D3-storage-c', 'GAGAL', format('melihat %s file orang lain', v_n));
    raise notice 'S-D3-storage-c SELECT orang lain: GAGAL (%s baris)', v_n;
  end if;
  -- DELETE file sendiri -> LOLOS.
  begin
    delete from storage.objects where bucket_id = 'payment_proofs' and name = '44444444-4444-4444-4444-444444444444/d3-test.jpg';
    insert into public._uji_security_results values ('S-D3-storage-d', 'LOLOS', 'DELETE file sendiri berhasil');
    raise notice 'S-D3-storage-d DELETE milik sendiri: LOLOS';
  exception when others then
    insert into public._uji_security_results values ('S-D3-storage-d', 'GAGAL', 'DELETE milik sendiri ditolak: ' || left(sqlerrm, 100));
    raise notice 'S-D3-storage-d DELETE milik sendiri: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S10/S11/S12: penulis service-role sah TIDAK diblokir guard ---'
set session authorization service_role;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
do $$
begin
  -- S10: confirm-manual-payment — UPDATE status paid + paid_at + confirmed_by.
  begin
    update public.payments set status = 'paid', paid_at = now(), confirmed_by = '33333333-3333-3333-3333-333333333333'
      where idempotency_key = 'sec-pay-a';
    if (select status from public.payments where idempotency_key = 'sec-pay-a') = 'paid' then
      insert into public._uji_security_results values ('S10', 'LOLOS', 'service_role konfirmasi manual (paid) berhasil');
      raise notice 'S10 confirm-manual-payment: LOLOS';
    else
      insert into public._uji_security_results values ('S10', 'GAGAL', 'tidak error tapi status bukan paid');
      raise notice 'S10 confirm-manual-payment: GAGAL';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S10', 'GAGAL', 'service_role konfirmasi manual ditolak: ' || left(sqlerrm, 100));
    raise notice 'S10 confirm-manual-payment: GAGAL (ditolak: %)', sqlerrm;
  end;
  -- S11: xendit-webhook paid + expired; request-refund.
  begin
    update public.payments set status = 'paid', paid_at = now() where idempotency_key = 'sec-pay-x1';
    update public.payments set status = 'expired' where idempotency_key = 'sec-pay-x2';
    update public.payments set status = 'refunded' where idempotency_key = 'sec-pay-r1';
    if (select status from public.payments where idempotency_key = 'sec-pay-x1') = 'paid'
       and (select status from public.payments where idempotency_key = 'sec-pay-x2') = 'expired'
       and (select status from public.payments where idempotency_key = 'sec-pay-r1') = 'refunded' then
      insert into public._uji_security_results values ('S11', 'LOLOS', 'service_role webhook paid/expired + refund berhasil');
      raise notice 'S11 webhook + refund: LOLOS';
    else
      insert into public._uji_security_results values ('S11', 'GAGAL', 'status akhir tidak sesuai harapan');
      raise notice 'S11 webhook + refund: GAGAL';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S11', 'GAGAL', 'service_role webhook/refund ditolak: ' || left(sqlerrm, 100));
    raise notice 'S11 webhook + refund: GAGAL (ditolak: %)', sqlerrm;
  end;
  -- S12: admin-set-role via service role — ubah role lalu kembalikan.
  begin
    update public.users set role = 'partner' where id = '44444444-4444-4444-4444-444444444444';
    if (select role from public.users where id = '44444444-4444-4444-4444-444444444444') = 'partner' then
      update public.users set role = 'customer' where id = '44444444-4444-4444-4444-444444444444';
      if (select role from public.users where id = '44444444-4444-4444-4444-444444444444') = 'customer' then
        insert into public._uji_security_results values ('S12', 'LOLOS', 'service_role ubah role (admin-set-role) berhasil + dikembalikan');
        raise notice 'S12 admin-set-role via service role: LOLOS';
      else
        insert into public._uji_security_results values ('S12', 'GAGAL', 'role tidak kembali ke customer');
        raise notice 'S12: GAGAL (role tidak kembali)';
      end if;
    else
      insert into public._uji_security_results values ('S12', 'GAGAL', 'tidak error tapi role bukan partner');
      raise notice 'S12: GAGAL';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S12', 'GAGAL', 'service_role ubah role ditolak: ' || left(sqlerrm, 100));
    raise notice 'S12 admin-set-role: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S-RPR: refresh_partner_rating (1-4) ---'
-- S-RPR1: RPC langsung oleh authenticated menghitung ulang ke nilai benar,
-- tanpa mengubah kolom lain. ID mitra diambil dari VIEW (tabel dasar tidak
-- terlihat pelanggan — RLS), verifikasi dilakukan sebagai postgres.
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_pid uuid := (select id from public.partner_profiles_public where display_name = 'Mitra Uji Bersih');
begin
  begin
    perform public.refresh_partner_rating(v_pid);
    insert into public._uji_security_results values ('S-RPR1-exec', 'LOLOS', 'RPC langsung refresh_partner_rating sebagai authenticated tidak error');
    raise notice 'S-RPR1-exec RPC langsung: LOLOS';
  exception when others then
    insert into public._uji_security_results values ('S-RPR1', 'GAGAL', 'RPC langsung ditolak: ' || left(sqlerrm, 100)) on conflict (test_id) do nothing;
    raise notice 'S-RPR1 RPC langsung: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
-- (P2 — 5 Des 2026) S-RPR1 TIDAK LAGI mengharapkan angka absolut 5.00/1
-- dari review UJI 3 (test_functional.sql): harapan dihitung dari agregat
-- AKTUAL review non-deleted mitra ini (avg + count). RPC harus
-- menghasilkan persis agregat itu; kontrol non-vacuous: setidaknya 1
-- review harus ada (bila review UJI 3 hilang, v_cnt=0 -> GAGAL).
-- display_name tetap harus tidak berubah.
do $$
declare
  v_ok boolean;
  v_avg numeric;
  v_cnt int;
begin
  select round(avg(rating), 2), count(*) into v_avg, v_cnt
    from public.reviews
   where partner_id = (select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222')
     and deleted_at is null;
  select (display_name = 'Mitra Uji Bersih' and rating_avg = coalesce(v_avg, 0) and rating_count = v_cnt and v_cnt >= 1)
    into v_ok from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222';
  if coalesce(v_ok, false) then
    insert into public._uji_security_results values ('S-RPR1', 'LOLOS', format('RPC langsung menghitung ulang ke agregat aktual (%s/%s), display_name tidak berubah', coalesce(v_avg, 0), v_cnt)) on conflict (test_id) do nothing;
    raise notice 'S-RPR1 RPC langsung: LOLOS (%s/%s)', coalesce(v_avg, 0), v_cnt;
  else
    insert into public._uji_security_results values ('S-RPR1', 'GAGAL', format('rating/display_name setelah RPC tidak sesuai agregat aktual (avg=%s count=%s)', v_avg, v_cnt)) on conflict (test_id) do nothing;
    raise notice 'S-RPR1 RPC langsung: GAGAL';
  end if;
end $$;
-- S-RPR2: review INSERT/UPDATE/DELETE (soft) tetap memperbarui rating.
-- Aksi sebagai authenticated, verifikasi sebagai postgres (RLS).
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_pid uuid := (select id from public.partner_profiles_public where display_name = 'Mitra Uji Bersih');
begin
  begin
    insert into public.reviews (booking_id, customer_id, partner_id, rating, comment)
      values ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5', '11111111-1111-1111-1111-111111111111', v_pid, 5, 'Sangat bagus.');
    insert into public._uji_security_results values ('S-RPR2-ins', 'LOLOS', 'review INSERT sebagai authenticated berhasil');
    raise notice 'S-RPR2-ins review INSERT: LOLOS';
  exception when others then
    insert into public._uji_security_results values ('S-RPR2a', 'GAGAL', 'review INSERT ditolak: ' || left(sqlerrm, 100)) on conflict (test_id) do nothing;
    raise notice 'S-RPR2 review INSERT: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
do $$
declare
  v_avg numeric;
  v_cnt int;
begin
  select round(avg(rating), 2), count(*) into v_avg, v_cnt
    from public.reviews
   where partner_id = (select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222')
     and deleted_at is null;
  if (select rating_avg = coalesce(v_avg, 0) and rating_count = v_cnt and v_cnt >= 2 from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222') then
    insert into public._uji_security_results values ('S-RPR2a', 'LOLOS', format('review INSERT: rating = agregat aktual %s/%s', v_avg, v_cnt)) on conflict (test_id) do nothing;
    raise notice 'S-RPR2a review INSERT: LOLOS (%s/%s)', v_avg, v_cnt;
  else
    insert into public._uji_security_results values ('S-RPR2a', 'GAGAL', format('rating setelah INSERT tidak sesuai agregat aktual (avg=%s count=%s)', v_avg, v_cnt)) on conflict (test_id) do nothing;
    raise notice 'S-RPR2a review INSERT: GAGAL';
  end if;
end $$;
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  begin
    update public.reviews set rating = 4
     where booking_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5' and deleted_at is null;
    insert into public._uji_security_results values ('S-RPR2-upd', 'LOLOS', 'review UPDATE sebagai authenticated berhasil');
    raise notice 'S-RPR2-upd review UPDATE: LOLOS';
  exception when others then
    insert into public._uji_security_results values ('S-RPR2b', 'GAGAL', 'review UPDATE ditolak: ' || left(sqlerrm, 100)) on conflict (test_id) do nothing;
    raise notice 'S-RPR2 review UPDATE: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
do $$
declare
  v_avg numeric;
  v_cnt int;
begin
  select round(avg(rating), 2), count(*) into v_avg, v_cnt
    from public.reviews
   where partner_id = (select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222')
     and deleted_at is null;
  if (select rating_avg = coalesce(v_avg, 0) and rating_count = v_cnt and v_cnt >= 2 from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222') then
    insert into public._uji_security_results values ('S-RPR2b', 'LOLOS', format('review UPDATE 5->4: rating = agregat aktual %s/%s', v_avg, v_cnt)) on conflict (test_id) do nothing;
    raise notice 'S-RPR2b review UPDATE: LOLOS (%s/%s)', v_avg, v_cnt;
  else
    insert into public._uji_security_results values ('S-RPR2b', 'GAGAL', format('rating setelah UPDATE tidak sesuai agregat aktual (avg=%s count=%s)', v_avg, v_cnt)) on conflict (test_id) do nothing;
    raise notice 'S-RPR2b review UPDATE: GAGAL';
  end if;
end $$;
set session authorization authenticated;
-- Soft-delete review adalah tugas ADMIN (komentar 0002): sebagai customer,
-- baris baru (deleted_at NOT NULL) melanggar USING policy reviews_select
-- (deleted_at IS NULL OR is_admin()) — perilaku RLS bawaan 0002, BUKAN
-- regresi 0008, jadi tidak diubah di sini.
select set_config('sewaan.test_uid', '33333333-3333-3333-3333-333333333333', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  begin
    update public.reviews set deleted_at = now()
     where booking_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5' and deleted_at is null;
    insert into public._uji_security_results values ('S-RPR2-del', 'LOLOS', 'review soft-DELETE sebagai admin berhasil');
    raise notice 'S-RPR2-del review soft-DELETE: LOLOS';
  exception when others then
    insert into public._uji_security_results values ('S-RPR2c', 'GAGAL', 'review soft-DELETE ditolak: ' || left(sqlerrm, 100)) on conflict (test_id) do nothing;
    raise notice 'S-RPR2 review soft-DELETE: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
do $$
declare
  v_avg numeric;
  v_cnt int;
begin
  select round(avg(rating), 2), count(*) into v_avg, v_cnt
    from public.reviews
   where partner_id = (select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222')
     and deleted_at is null;
  if (select rating_avg = coalesce(v_avg, 0) and rating_count = v_cnt and v_cnt >= 1 from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222') then
    insert into public._uji_security_results values ('S-RPR2c', 'LOLOS', format('review soft-DELETE: rating = agregat aktual %s/%s', v_avg, v_cnt)) on conflict (test_id) do nothing;
    raise notice 'S-RPR2c review soft-DELETE: LOLOS (%s/%s)', v_avg, v_cnt;
  else
    insert into public._uji_security_results values ('S-RPR2c', 'GAGAL', format('rating setelah soft-DELETE tidak sesuai agregat aktual (avg=%s count=%s)', v_avg, v_cnt)) on conflict (test_id) do nothing;
    raise notice 'S-RPR2c review soft-DELETE: GAGAL';
  end if;
end $$;
-- S-RPR3: anon RPC refresh_partner_rating HARUS GAGAL (A2).
set session authorization anon;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"anon"}', false);
do $$
begin
  begin
    perform public.refresh_partner_rating((select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222'));
    insert into public._uji_security_results values ('S-RPR3', 'GAGAL', 'anon RPC refresh_partner_rating tidak ditolak');
    raise notice 'S-RPR3 anon RPC rating: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2) Atribusi: anon tidak punya EXECUTE atas refresh_partner_rating
    -- -> 42501 'permission denied for function' (matriks S-A2).
    if sqlstate = '42501' and sqlerrm like '%permission denied for function%refresh_partner_rating%' then
      insert into public._uji_security_results values ('S-RPR3', 'LOLOS', 'ditolak 42501: ' || left(sqlerrm, 100));
      raise notice 'S-RPR3 anon RPC rating: LOLOS (ditolak 42501: %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S-RPR3', 'GAGAL', 'ditolak tapi bukan permission denied for function: ' || left(sqlerrm, 100));
      raise notice 'S-RPR3 anon RPC rating: GAGAL (ditolak bukan 42501: %)', sqlerrm;
    end if;
  end;
end $$;
reset session authorization;
-- S-RPR4: tidak ada parameter nilai arbitrer; mitra tidak bisa set rating sendiri.
select set_config('sewaan.test_uid', '22222222-2222-2222-2222-222222222222', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  if (select proargnames = array['p_partner_id']::text[] from pg_proc where proname = 'refresh_partner_rating') then
    insert into public._uji_security_results values ('S-RPR4a', 'LOLOS', 'refresh_partner_rating hanya punya parameter p_partner_id (tanpa nilai rating)');
    raise notice 'S-RPR4a signature tanpa nilai arbitrer: LOLOS';
  else
    insert into public._uji_security_results values ('S-RPR4a', 'GAGAL', 'signature refresh_partner_rating berubah');
    raise notice 'S-RPR4a signature: GAGAL';
  end if;
end $$;
set session authorization authenticated;
do $$
begin
  begin
    update public.partner_profiles set rating_avg = 1.00 where user_id = '22222222-2222-2222-2222-222222222222';
    insert into public._uji_security_results values ('S-RPR4b', 'GAGAL', 'mitra mengubah rating_avg sendiri tidak ditolak');
    raise notice 'S-RPR4b mitra set rating sendiri: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2) Atribusi: penolakan HARUS dari guard_partner_profile_fields
    -- ('status verifikasi/rating hanya diubah admin/sistem', 0008 §8).
    if sqlerrm like '%status verifikasi/rating hanya diubah admin/sistem%' then
      insert into public._uji_security_results values ('S-RPR4b', 'LOLOS', 'ditolak guard profil mitra: ' || left(sqlerrm, 100));
      raise notice 'S-RPR4b mitra set rating sendiri: LOLOS (ditolak guard: %)', sqlerrm;
    else
      insert into public._uji_security_results values ('S-RPR4b', 'GAGAL', 'ditolak tapi bukan oleh guard profil mitra: ' || left(sqlerrm, 100));
      raise notice 'S-RPR4b mitra set rating sendiri: GAGAL (ditolak bukan oleh guard: %)', sqlerrm;
    end if;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S-RPR5 (P3-h): pindah review ke mitra lain -> KEDUA mitra dihitung ulang ---'
-- Review S-RPR2 (booking ...5, rating 4, soft-deleted) dipindah ke Mitra Dua
-- + dihapus status soft-delete-nya sebagai admin, lalu dikembalikan.
-- Harapan: Mitra Uji 5.00/1 (hanya review fixture), Mitra Dua 4.00/1.
set session authorization authenticated;
select set_config('sewaan.test_uid', '33333333-3333-3333-3333-333333333333', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_dua uuid := (select id from public.partner_profiles where user_id = '55555555-5555-5555-5555-555555555555');
begin
  begin
    update public.reviews set partner_id = v_dua, deleted_at = null
     where booking_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5';
    insert into public._uji_security_results values ('S-RPR5-move', 'LOLOS', 'admin memindah review ke Mitra Dua + un-delete berhasil');
    raise notice 'S-RPR5-move pindah review: LOLOS';
  exception when others then
    insert into public._uji_security_results values ('S-RPR5', 'GAGAL', 'pindah review ditolak: ' || left(sqlerrm, 100)) on conflict (test_id) do nothing;
    raise notice 'S-RPR5 pindah review: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
-- (P2) Harapan S-RPR5 dari agregat aktual tiap mitra (bukan 5.00/1 +
-- 4.00/1 absolut dari fixture UJI 3): setelah pindah, Mitra Dua HARUS
-- punya >=1 review (yang dipindah, rating 4) dan Mitra Uji tetap >=1
-- (review UJI 3); keduanya harus sama dengan agregatnya.
do $$
declare
  v_uji record;
  v_dua record;
  v_avg_uji numeric; v_cnt_uji int;
  v_avg_dua numeric; v_cnt_dua int;
begin
  select rating_avg, rating_count into v_uji from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222';
  select rating_avg, rating_count into v_dua from public.partner_profiles where user_id = '55555555-5555-5555-5555-555555555555';
  select round(avg(rating), 2), count(*) into v_avg_uji, v_cnt_uji from public.reviews
   where partner_id = (select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222') and deleted_at is null;
  select round(avg(rating), 2), count(*) into v_avg_dua, v_cnt_dua from public.reviews
   where partner_id = (select id from public.partner_profiles where user_id = '55555555-5555-5555-5555-555555555555') and deleted_at is null;
  if v_uji.rating_avg = coalesce(v_avg_uji, 0) and v_uji.rating_count = v_cnt_uji and v_cnt_uji >= 1
     and v_dua.rating_avg = coalesce(v_avg_dua, 0) and v_dua.rating_count = v_cnt_dua and v_cnt_dua >= 1 then
    insert into public._uji_security_results values ('S-RPR5', 'LOLOS', format('mitra lama %s/%s + mitra baru %s/%s = agregat aktual (keduanya dihitung ulang)', v_uji.rating_avg, v_uji.rating_count, v_dua.rating_avg, v_dua.rating_count)) on conflict (test_id) do nothing;
    raise notice 'S-RPR5 kedua mitra dihitung ulang: LOLOS (uji %s/%s, dua %s/%s)', v_uji.rating_avg, v_uji.rating_count, v_dua.rating_avg, v_dua.rating_count;
  else
    insert into public._uji_security_results values ('S-RPR5', 'GAGAL', format('mitra uji=%s/%s (agregat %s/%s), mitra dua=%s/%s (agregat %s/%s)', v_uji.rating_avg, v_uji.rating_count, v_avg_uji, v_cnt_uji, v_dua.rating_avg, v_dua.rating_count, v_avg_dua, v_cnt_dua)) on conflict (test_id) do nothing;
    raise notice 'S-RPR5: GAGAL (uji=%s/%s dua=%s/%s)', v_uji.rating_avg, v_uji.rating_count, v_dua.rating_avg, v_dua.rating_count;
  end if;
end $$;
-- Kembalikan: review kembali ke Mitra Uji + soft-delete (keadaan semula).
set session authorization authenticated;
select set_config('sewaan.test_uid', '33333333-3333-3333-3333-333333333333', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_uji uuid := (select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222');
begin
  update public.reviews set partner_id = v_uji, deleted_at = now()
   where booking_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa5';
  insert into public._uji_security_results values ('S-RPR5-restore', 'LOLOS', 'review dikembalikan ke Mitra Uji + soft-delete');
  raise notice 'S-RPR5-restore: LOLOS';
exception when others then
  insert into public._uji_security_results values ('S-RPR5-restore', 'GAGAL', 'pengembalian review ditolak: ' || left(sqlerrm, 100));
  raise notice 'S-RPR5-restore: GAGAL (ditolak: %)', sqlerrm;
end $$;
reset session authorization;
do $$
declare
  v_uji record;
  v_dua record;
  v_avg_uji numeric; v_cnt_uji int;
  v_avg_dua numeric; v_cnt_dua int;
begin
  select rating_avg, rating_count into v_uji from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222';
  select rating_avg, rating_count into v_dua from public.partner_profiles where user_id = '55555555-5555-5555-5555-555555555555';
  select round(avg(rating), 2), count(*) into v_avg_uji, v_cnt_uji from public.reviews
   where partner_id = (select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222') and deleted_at is null;
  select round(avg(rating), 2), count(*) into v_avg_dua, v_cnt_dua from public.reviews
   where partner_id = (select id from public.partner_profiles where user_id = '55555555-5555-5555-5555-555555555555') and deleted_at is null;
  -- (P2) Keadaan semula = agregat aktual: Mitra Uji >=1 review (UJI 3),
  -- Mitra Dua 0 review (agregat 0.00/0).
  if v_uji.rating_avg = coalesce(v_avg_uji, 0) and v_uji.rating_count = v_cnt_uji and v_cnt_uji >= 1
     and v_dua.rating_avg = coalesce(v_avg_dua, 0) and v_dua.rating_count = v_cnt_dua and v_cnt_dua = 0 then
    raise notice 'S-RPR5-restore keadaan semula: LOLOS (uji %s/%s, dua %s/%s)', v_uji.rating_avg, v_uji.rating_count, v_dua.rating_avg, v_dua.rating_count;
  else
    update public._uji_security_results set hasil = 'GAGAL',
      detail = format('setelah restore: uji=%s/%s (agregat %s/%s), dua=%s/%s (agregat %s/%s, harap 0 review)', v_uji.rating_avg, v_uji.rating_count, v_avg_uji, v_cnt_uji, v_dua.rating_avg, v_dua.rating_count, v_avg_dua, v_cnt_dua)
     where test_id = 'S-RPR5-restore';
    raise notice 'S-RPR5-restore keadaan semula: GAGAL (uji=%s/%s dua=%s/%s)', v_uji.rating_avg, v_uji.rating_count, v_dua.rating_avg, v_dua.rating_count;
  end if;
end $$;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S15: alur pemesanan penuh setelah 0008 (insert sebagai customer -> completed -> review) ---'
-- (P2 — 5 Des 2026) Tangkap counter SEBELUM alur S15 (sebagai postgres):
-- verifikasi S15b memakai DELTA (+1 per counter), bukan angka absolut
-- rapuh total_jobs=3/total_bookings=3 yang ikut menghitung booking
-- completed dari uji lain (S7, test_functional UJI 2) dan pecah bila ada
-- fixture completed baru. Kontrol non-vacuous tetap: delta harus tepat +1
-- (bukan >= 0) dan history/komisi tetap diperiksa per booking ini.
do $$
begin
  perform set_config('sewaan.s15_jobs_before', coalesce((select total_jobs::text from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222'), '0'), false);
  perform set_config('sewaan.s15_books_before', coalesce((select total_bookings::text from public.customer_profiles where user_id = '11111111-1111-1111-1111-111111111111'), '0'), false);
end $$;
-- S15a: INSERT booking sebagai authenticated CUST1 (policy via view DEV-C1).
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    -- ID mitra dari VIEW (tabel dasar tidak terlihat pelanggan — RLS C1).
    select 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa15', '11111111-1111-1111-1111-111111111111', v.id, ps.id,
      'Jl. Contoh No. 1, Neglasari, Tangerang', now() + interval '2 hours',
      100000, 0, 100000, 0, 100000, 'cash'
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
    where v.display_name = 'Mitra Uji Bersih'
      and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
    if (select status = 'pending' and booking_code ~ '^SWN-[0-9]{8}-[0-9]{4,}$'
          from public.bookings where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa15') then
      insert into public._uji_security_results values ('S15a', 'LOLOS', 'INSERT booking sebagai customer berhasil (policy via view), kode otomatis');
      raise notice 'S15a INSERT booking sebagai customer: LOLOS';
    else
      insert into public._uji_security_results values ('S15a', 'GAGAL', 'booking terbentuk tapi status/kode salah');
      raise notice 'S15a INSERT booking: GAGAL';
    end if;
  exception when others then
    insert into public._uji_security_results values ('S15a', 'GAGAL', 'INSERT booking sebagai customer ditolak: ' || left(sqlerrm, 100));
    raise notice 'S15a INSERT booking: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
-- S15b: transisi mitra sampai completed (aksi sebagai mitra).
select set_config('sewaan.test_uid', '22222222-2222-2222-2222-222222222222', false);
do $$
begin
  begin
    perform public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa15', 'accepted', '22222222-2222-2222-2222-222222222222', null);
    perform public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa15', 'on_the_way', '22222222-2222-2222-2222-222222222222', null);
    perform public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa15', 'in_progress', '22222222-2222-2222-2222-222222222222', null);
    perform public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa15', 'completed', '22222222-2222-2222-2222-222222222222', null);
    raise notice 'S15b transisi 4x: LOLOS';
  exception when others then
    insert into public._uji_security_results values ('S15b', 'GAGAL', 'transisi ditolak: ' || left(sqlerrm, 100)) on conflict (test_id) do nothing;
    raise notice 'S15b alur sampai completed: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
-- Verifikasi sebagai postgres: customer_profiles tidak terlihat mitra (RLS).
reset session authorization;
do $$
declare
  v_st booking_status;
  v_jobs_before int := current_setting('sewaan.s15_jobs_before', true)::int;
  v_books_before int := current_setting('sewaan.s15_books_before', true)::int;
  v_jobs_after int;
  v_books_after int;
begin
  select status into v_st from public.bookings where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa15';
  select total_jobs into v_jobs_after from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222';
  select total_bookings into v_books_after from public.customer_profiles where user_id = '11111111-1111-1111-1111-111111111111';
  if v_st = 'completed'
     and exists (select 1 from public.commissions where booking_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa15' and rate_percent = 0)
     and (select count(*) from public.booking_status_history where booking_id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa15') = 4
     and v_jobs_after = v_jobs_before + 1
     and v_books_after = v_books_before + 1 then
    insert into public._uji_security_results values ('S15b', 'LOLOS', format('pending->completed: komisi terbentuk, history=4, total_jobs %s->%s, total_bookings %s->%s (delta +1)', v_jobs_before, v_jobs_after, v_books_before, v_books_after)) on conflict (test_id) do nothing;
    raise notice 'S15b alur sampai completed: LOLOS';
  else
    insert into public._uji_security_results values ('S15b', 'GAGAL', format('status=%s, komisi/history/counter tidak sesuai (jobs %s->%s harap +1, books %s->%s harap +1)', v_st, v_jobs_before, v_jobs_after, v_books_before, v_books_after)) on conflict (test_id) do nothing;
    raise notice 'S15b alur sampai completed: GAGAL (status=%s)', v_st;
  end if;
end $$;
-- S15c: review sebagai pelanggan -> rating mitra 4.50/2.
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
set session authorization authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  begin
    insert into public.reviews (booking_id, customer_id, partner_id, rating, comment)
    -- ID mitra dari VIEW (tabel dasar tidak terlihat pelanggan — RLS C1).
    select 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa15', '11111111-1111-1111-1111-111111111111', id, 4, 'Bagus.'
      from public.partner_profiles_public where display_name = 'Mitra Uji Bersih';
    raise notice 'S15c INSERT review: LOLOS';
  exception when others then
    insert into public._uji_security_results values ('S15c', 'GAGAL', 'review S15 ditolak: ' || left(sqlerrm, 100)) on conflict (test_id) do nothing;
    raise notice 'S15c review: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
-- Verifikasi rating sebagai postgres (partner_profiles tidak terlihat pelanggan).
reset session authorization;
do $$
declare
  v_avg numeric;
  v_cnt int;
begin
  select round(avg(rating), 2), count(*) into v_avg, v_cnt
    from public.reviews
   where partner_id = (select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222')
     and deleted_at is null;
  -- (P2) Harapan dari agregat aktual (bukan 4.50/2 absolut): review S15
  -- (rating 4) ditambah review UJI 3 (rating 5) -> agregat; kontrol
  -- non-vacuous: review S15 harus ikut terhitung (count naik vs sebelum).
  if (select rating_avg = coalesce(v_avg, 0) and rating_count = v_cnt and v_cnt >= 2 from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222') then
    insert into public._uji_security_results values ('S15c', 'LOLOS', format('review S15: rating mitra = agregat aktual %s/%s', v_avg, v_cnt)) on conflict (test_id) do nothing;
    raise notice 'S15c review -> rating: LOLOS (%s/%s)', v_avg, v_cnt;
  else
    insert into public._uji_security_results values ('S15c', 'GAGAL', format('rating setelah review S15 tidak sesuai agregat aktual (avg=%s count=%s)', v_avg, v_cnt)) on conflict (test_id) do nothing;
    raise notice 'S15c review -> rating: GAGAL';
  end if;
end $$;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S-F2/S-F3/S-F4 (P1-F): flag internal di-reset di akhir fungsi ---'
-- S-F2: transition_booking lalu UPDATE lain dalam transaksi yang sama —
-- UPDATE kedua HARUS tetap dijaga guard (bukan lolos karena flag masih true).
-- Booking khusus S-F2 (tidak dipakai uji lain) agar kegagalan tidak merusak
-- keadaan uji lain.
insert into public.bookings
  (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
   service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
select 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa20', '44444444-4444-4444-4444-444444444444', pp.id, ps.id,
  'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash'
from public.partner_profiles pp
join public.partner_services ps on ps.partner_id = pp.id
where pp.user_id = '22222222-2222-2222-2222-222222222222'
  and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji')
on conflict (id) do nothing;
begin;
select set_config('sewaan.test_uid', '22222222-2222-2222-2222-222222222222', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
select public.transition_booking('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa20', 'accepted', '22222222-2222-2222-2222-222222222222', null);
do $$
begin
  if not public.is_internal() then
    insert into public._uji_security_results values ('S-F2-flag', 'LOLOS', 'is_internal()=false tepat setelah transition_booking kembali');
    raise notice 'S-F2-flag reset setelah transition_booking: LOLOS';
  else
    insert into public._uji_security_results values ('S-F2-flag', 'GAGAL', 'flag masih true setelah transition_booking kembali');
    raise notice 'S-F2-flag: GAGAL (flag masih true)';
  end if;
end $$;
do $$
begin
  begin
    update public.bookings set status = 'completed' where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa20';
    insert into public._uji_security_results values ('S-F2', 'GAGAL', 'UPDATE langsung kedua dalam transaksi yang sama tidak ditolak (flag bocor!)');
    raise notice 'S-F2 UPDATE kedua dalam transaksi: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%hanya diubah lewat transition_booking%' then
      insert into public._uji_security_results values ('S-F2', 'LOLOS', 'UPDATE kedua ditolak guard_bookings_update (flag sudah reset)');
      raise notice 'S-F2 UPDATE kedua: LOLOS (ditolak guard)';
    else
      insert into public._uji_security_results values ('S-F2', 'GAGAL', 'ditolak tapi bukan oleh guard_bookings_update: ' || left(sqlerrm, 100));
      raise notice 'S-F2 UPDATE kedua: GAGAL (ditolak bukan oleh guard: %)', sqlerrm;
    end if;
  end;
end $$;
commit;
do $$
begin
  if (select status from public.bookings where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaa20') = 'accepted' then
    raise notice 'S-F2 status akhir accepted (UPDATE kedua tidak diterapkan): LOLOS';
  else
    update public._uji_security_results set hasil = 'GAGAL',
      detail = 'status akhir bukan accepted — UPDATE kedua ternyata diterapkan'
     where test_id = 'S-F2';
    raise notice 'S-F2 status akhir bukan accepted: GAGAL';
  end if;
end $$;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
-- S-F3: refresh_partner_rating lalu UPDATE rating langsung — HARUS ditolak.
begin;
select public.refresh_partner_rating((select id from public.partner_profiles where user_id = '22222222-2222-2222-2222-222222222222'));
do $$
begin
  if not public.is_internal() then
    insert into public._uji_security_results values ('S-F3-flag', 'LOLOS', 'is_internal()=false tepat setelah refresh_partner_rating kembali');
    raise notice 'S-F3-flag reset setelah refresh_partner_rating: LOLOS';
  else
    insert into public._uji_security_results values ('S-F3-flag', 'GAGAL', 'flag masih true setelah refresh_partner_rating kembali');
    raise notice 'S-F3-flag: GAGAL (flag masih true)';
  end if;
end $$;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  begin
    update public.partner_profiles set rating_avg = 1.00 where user_id = '22222222-2222-2222-2222-222222222222';
    insert into public._uji_security_results values ('S-F3', 'GAGAL', 'UPDATE rating langsung setelah refresh tidak ditolak (flag bocor!)');
    raise notice 'S-F3 UPDATE rating setelah refresh: GAGAL (tidak ditolak!)';
  exception when others then
    -- (P2) Atribusi: penolakan HARUS dari guard_partner_profile_fields
    -- ('status verifikasi/rating hanya diubah admin/sistem') — bukti flag
    -- internal sudah reset (S-F3-flag) sehingga yang menolak adalah guard,
    -- bukan sisa flag dari refresh_partner_rating.
    if sqlerrm like '%status verifikasi/rating hanya diubah admin/sistem%' then
      insert into public._uji_security_results values ('S-F3', 'LOLOS', 'UPDATE rating langsung ditolak guard_partner_profile_fields (flag sudah reset): ' || left(sqlerrm, 60));
      raise notice 'S-F3 UPDATE rating setelah refresh: LOLOS (ditolak guard)';
    else
      insert into public._uji_security_results values ('S-F3', 'GAGAL', 'ditolak tapi bukan oleh guard_partner_profile_fields: ' || left(sqlerrm, 100));
      raise notice 'S-F3 UPDATE rating setelah refresh: GAGAL (ditolak bukan oleh guard: %)', sqlerrm;
    end if;
  end;
end $$;
commit;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
-- S-F4: auto_cancel_stale_pending lalu periksa flag mati.
do $$
declare
  n int := public.auto_cancel_stale_pending();
begin
  if not public.is_internal() then
    insert into public._uji_security_results values ('S-F4', 'LOLOS', format('auto_cancel mengembalikan %s; is_internal()=false setelahnya', n));
    raise notice 'S-F4 reset setelah auto_cancel: LOLOS (n=%)', n;
  else
    insert into public._uji_security_results values ('S-F4', 'GAGAL', 'flag masih true setelah auto_cancel_stale_pending kembali');
    raise notice 'S-F4: GAGAL (flag masih true)';
  end if;
end $$;

\echo '--- S-RLS: RLS aktif di semua tabel inti ---'
do $$
declare
  v_n int;
  v_p int;
begin
  select count(*) into v_n from pg_class c
    join pg_namespace n on n.oid = c.relnamespace
   where n.nspname = 'public' and c.relkind = 'r' and c.relrowsecurity
     and c.relname in ('users','customer_profiles','partner_profiles','partner_documents',
       'categories','services','partner_services','addresses','service_areas','bookings',
       'booking_status_history','payments','payment_events','reviews','notifications',
       'complaints','commissions','admin_activity_logs');
  select count(*) into v_p from pg_policies where schemaname = 'public';
  if v_n = 18 then
    insert into public._uji_security_results values ('S-RLS', 'LOLOS', format('RLS aktif 18/18 tabel inti; total policy public=%s', v_p));
    raise notice 'S-RLS RLS 18 tabel: LOLOS (policy public=%s)', v_p;
  else
    insert into public._uji_security_results values ('S-RLS', 'GAGAL', format('RLS aktif hanya %s/18 tabel', v_n));
    raise notice 'S-RLS RLS 18 tabel: GAGAL (%s/18)', v_n;
  end if;
end $$;

\echo '--- S-D2 (P1-KOMISI): harga nonzero + validasi konfigurasi + sinkronisasi komisi ---'
-- Harga layanan mitra uji = 100000. Blok ini (P1, 5 Des 2026):
--   (a) fee nonzero 5000 + rate nonzero 10%: INSERT benar (100000/5000/
--       105000/10500/94500) lolos, fee/rate salah ditolak, tiap kolom harga
--       dimanipulasi satu-per-satu ditolak, UPDATE harga ditolak.
--   (b) konfigurasi rusak fail-closed: rate/fee non-angka/negatif/desimal/
--       di luar rentang -> RAISE (bukan diam-diam 0).
--   (c) sinkronisasi komisi: rate berubah antara INSERT dan completed ->
--       bookings.commission_amount/partner_amount diselaraskan dengan
--       baris commissions (otoritatif payout).
-- Nilai platform_settings DISIMPAN di awal dan DIKEMBALIKAN + diverifikasi
-- di akhir blok (save/restore eksplisit), agar uji lain tidak rusak.
do $$
begin
  perform set_config('sewaan.test_fee_saved', coalesce((select value from public.platform_settings where key = 'service_fee_default'), ''), false);
  perform set_config('sewaan.test_rate_saved', coalesce((select value from public.platform_settings where key = 'commission_rate_percent'), ''), false);
end $$;
-- (b1) get_commission_rate() langsung: nilai rusak HARUS raise.
do $$
declare
  v_bad text;
begin
  -- S-D2-cfg-rate-abc: 'abc'.
  update public.platform_settings set value = 'abc' where key = 'commission_rate_percent';
  begin
    perform public.get_commission_rate();
    insert into public._uji_security_results values ('S-D2-cfg-rate-abc', 'GAGAL', 'rate=abc tidak raise');
    raise notice 'S-D2-cfg-rate-abc: GAGAL (tidak raise!)';
  exception when others then
    if sqlerrm like '%commission_rate_percent tidak valid%' then
      insert into public._uji_security_results values ('S-D2-cfg-rate-abc', 'LOLOS', 'rate=abc raise: ' || left(sqlerrm, 60));
      raise notice 'S-D2-cfg-rate-abc: LOLOS (raise)';
    else
      insert into public._uji_security_results values ('S-D2-cfg-rate-abc', 'GAGAL', 'raise tapi pesan salah: ' || left(sqlerrm, 100));
      raise notice 'S-D2-cfg-rate-abc: GAGAL (pesan salah: %)', sqlerrm;
    end if;
  end;
  -- S-D2-cfg-rate-neg: '-5'.
  update public.platform_settings set value = '-5' where key = 'commission_rate_percent';
  begin
    perform public.get_commission_rate();
    insert into public._uji_security_results values ('S-D2-cfg-rate-neg', 'GAGAL', 'rate=-5 tidak raise');
    raise notice 'S-D2-cfg-rate-neg: GAGAL (tidak raise!)';
  exception when others then
    if sqlerrm like '%commission_rate_percent tidak valid%' then
      insert into public._uji_security_results values ('S-D2-cfg-rate-neg', 'LOLOS', 'rate=-5 raise: ' || left(sqlerrm, 60));
      raise notice 'S-D2-cfg-rate-neg: LOLOS (raise)';
    else
      insert into public._uji_security_results values ('S-D2-cfg-rate-neg', 'GAGAL', 'raise tapi pesan salah: ' || left(sqlerrm, 100));
      raise notice 'S-D2-cfg-rate-neg: GAGAL (pesan salah: %)', sqlerrm;
    end if;
  end;
  -- S-D2-cfg-rate-dec: '10.5'.
  update public.platform_settings set value = '10.5' where key = 'commission_rate_percent';
  begin
    perform public.get_commission_rate();
    insert into public._uji_security_results values ('S-D2-cfg-rate-dec', 'GAGAL', 'rate=10.5 tidak raise');
    raise notice 'S-D2-cfg-rate-dec: GAGAL (tidak raise!)';
  exception when others then
    if sqlerrm like '%commission_rate_percent tidak valid%' then
      insert into public._uji_security_results values ('S-D2-cfg-rate-dec', 'LOLOS', 'rate=10.5 raise: ' || left(sqlerrm, 60));
      raise notice 'S-D2-cfg-rate-dec: LOLOS (raise)';
    else
      insert into public._uji_security_results values ('S-D2-cfg-rate-dec', 'GAGAL', 'raise tapi pesan salah: ' || left(sqlerrm, 100));
      raise notice 'S-D2-cfg-rate-dec: GAGAL (pesan salah: %)', sqlerrm;
    end if;
  end;
  -- S-D2-cfg-rate-over: '101' (di luar rentang 0-100).
  update public.platform_settings set value = '101' where key = 'commission_rate_percent';
  begin
    perform public.get_commission_rate();
    insert into public._uji_security_results values ('S-D2-cfg-rate-over', 'GAGAL', 'rate=101 tidak raise');
    raise notice 'S-D2-cfg-rate-over: GAGAL (tidak raise!)';
  exception when others then
    if sqlerrm like '%commission_rate_percent di luar rentang%' then
      insert into public._uji_security_results values ('S-D2-cfg-rate-over', 'LOLOS', 'rate=101 raise: ' || left(sqlerrm, 60));
      raise notice 'S-D2-cfg-rate-over: LOLOS (raise)';
    else
      insert into public._uji_security_results values ('S-D2-cfg-rate-over', 'GAGAL', 'raise tapi pesan salah: ' || left(sqlerrm, 100));
      raise notice 'S-D2-cfg-rate-over: GAGAL (pesan salah: %)', sqlerrm;
    end if;
  end;
  -- Kembalikan rate ke nilai simpanan (seed 0) sebelum uji jalur INSERT.
  update public.platform_settings set value = current_setting('sewaan.test_rate_saved', true) where key = 'commission_rate_percent';
end $$;
-- (b2) Jalur INSERT sebagai pelanggan dengan konfigurasi rusak.
-- S-D2-cfg-rate-insert: rate='abc' -> INSERT booking HARUS ditolak guard harga.
update public.platform_settings set value = 'abc' where key = 'commission_rate_percent';
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_pid uuid;
  v_psid uuid;
begin
  select v.id, ps.id into v_pid, v_psid
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
   where v.display_name = 'Mitra Uji Bersih'
     and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd41', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash');
    insert into public._uji_security_results values ('S-D2-cfg-rate-insert', 'GAGAL', 'INSERT dengan rate=abc tidak ditolak');
    raise notice 'S-D2-cfg-rate-insert: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%commission_rate_percent tidak valid%' then
      insert into public._uji_security_results values ('S-D2-cfg-rate-insert', 'LOLOS', 'INSERT ditolak konfigurasi rate rusak: ' || left(sqlerrm, 60));
      raise notice 'S-D2-cfg-rate-insert: LOLOS (ditolak)';
    else
      insert into public._uji_security_results values ('S-D2-cfg-rate-insert', 'GAGAL', 'ditolak tapi bukan oleh validasi rate: ' || left(sqlerrm, 100));
      raise notice 'S-D2-cfg-rate-insert: GAGAL (ditolak bukan oleh validasi: %)', sqlerrm;
    end if;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
update public.platform_settings set value = current_setting('sewaan.test_rate_saved', true) where key = 'commission_rate_percent';
-- S-D2-cfg-fee-dec: fee='12.5' -> INSERT HARUS ditolak validasi fee.
update public.platform_settings set value = '12.5' where key = 'service_fee_default';
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_pid uuid;
  v_psid uuid;
begin
  select v.id, ps.id into v_pid, v_psid
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
   where v.display_name = 'Mitra Uji Bersih'
     and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd41', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash');
    insert into public._uji_security_results values ('S-D2-cfg-fee-dec', 'GAGAL', 'INSERT dengan fee=12.5 tidak ditolak');
    raise notice 'S-D2-cfg-fee-dec: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%service_fee_default tidak valid%' then
      insert into public._uji_security_results values ('S-D2-cfg-fee-dec', 'LOLOS', 'INSERT ditolak konfigurasi fee rusak: ' || left(sqlerrm, 60));
      raise notice 'S-D2-cfg-fee-dec: LOLOS (ditolak)';
    else
      insert into public._uji_security_results values ('S-D2-cfg-fee-dec', 'GAGAL', 'ditolak tapi bukan oleh validasi fee: ' || left(sqlerrm, 100));
      raise notice 'S-D2-cfg-fee-dec: GAGAL (ditolak bukan oleh validasi: %)', sqlerrm;
    end if;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
update public.platform_settings set value = current_setting('sewaan.test_fee_saved', true) where key = 'service_fee_default';
-- S-D2-cfg-fee-empty: fee='' -> INSERT HARUS ditolak ('' adalah nilai ADA tapi tidak valid).
update public.platform_settings set value = '' where key = 'service_fee_default';
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_pid uuid;
  v_psid uuid;
begin
  select v.id, ps.id into v_pid, v_psid
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
   where v.display_name = 'Mitra Uji Bersih'
     and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd41', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash');
    insert into public._uji_security_results values ('S-D2-cfg-fee-empty', 'GAGAL', 'INSERT dengan fee='''' tidak ditolak');
    raise notice 'S-D2-cfg-fee-empty: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%service_fee_default tidak valid%' then
      insert into public._uji_security_results values ('S-D2-cfg-fee-empty', 'LOLOS', 'INSERT ditolak konfigurasi fee kosong: ' || left(sqlerrm, 60));
      raise notice 'S-D2-cfg-fee-empty: LOLOS (ditolak)';
    else
      insert into public._uji_security_results values ('S-D2-cfg-fee-empty', 'GAGAL', 'ditolak tapi bukan oleh validasi fee: ' || left(sqlerrm, 100));
      raise notice 'S-D2-cfg-fee-empty: GAGAL (ditolak bukan oleh validasi: %)', sqlerrm;
    end if;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
update public.platform_settings set value = current_setting('sewaan.test_fee_saved', true) where key = 'service_fee_default';
-- (a) Harga nonzero: fee=5000, rate=10% -> harga benar 100000/5000/105000/10500/94500.
update public.platform_settings set value = '5000' where key = 'service_fee_default';
update public.platform_settings set value = '10' where key = 'commission_rate_percent';
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_pid uuid;
  v_psid uuid;
begin
  select v.id, ps.id into v_pid, v_psid
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
   where v.display_name = 'Mitra Uji Bersih'
     and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
  -- S-D2-fee-ok (kontrol positif): harga benar HARUS lolos.
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd41', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 5000, 105000, 10500, 94500, 'cash');
    insert into public._uji_security_results values ('S-D2-fee-ok', 'LOLOS', 'harga nonzero benar (100000/5000/105000/10500/94500) diterima');
    raise notice 'S-D2-fee-ok harga benar: LOLOS';
  exception when others then
    insert into public._uji_security_results values ('S-D2-fee-ok', 'GAGAL', 'harga benar ditolak: ' || left(sqlerrm, 100));
    raise notice 'S-D2-fee-ok harga benar: GAGAL (ditolak: %)', sqlerrm;
  end;
  -- S-D2-fee-bad: fee=0/total=100000/komisi=0 (konsisten dengan nilai salah) HARUS ditolak.
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd42', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash');
    insert into public._uji_security_results values ('S-D2-fee-bad', 'GAGAL', 'fee=0/total=100000 tidak ditolak');
    raise notice 'S-D2-fee-bad fee salah: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%harga booking tidak sesuai%' then
      insert into public._uji_security_results values ('S-D2-fee-bad', 'LOLOS', 'ditolak trigger harga');
      raise notice 'S-D2-fee-bad fee salah: LOLOS (ditolak trigger)';
    else
      insert into public._uji_security_results values ('S-D2-fee-bad', 'GAGAL', 'ditolak tapi bukan oleh trigger harga: ' || left(sqlerrm, 100));
      raise notice 'S-D2-fee-bad fee salah: GAGAL (ditolak bukan oleh trigger: %)', sqlerrm;
    end if;
  end;
  -- S-D2-rate-bad: komisi=0/partner=105000 padahal rate=10% HARUS ditolak.
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd43', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 5000, 105000, 0, 105000, 'cash');
    insert into public._uji_security_results values ('S-D2-rate-bad', 'GAGAL', 'komisi=0 padahal rate=10% tidak ditolak');
    raise notice 'S-D2-rate-bad komisi salah: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%harga booking tidak sesuai%' then
      insert into public._uji_security_results values ('S-D2-rate-bad', 'LOLOS', 'ditolak trigger harga');
      raise notice 'S-D2-rate-bad komisi salah: LOLOS (ditolak trigger)';
    else
      insert into public._uji_security_results values ('S-D2-rate-bad', 'GAGAL', 'ditolak tapi bukan oleh trigger harga: ' || left(sqlerrm, 100));
      raise notice 'S-D2-rate-bad komisi salah: GAGAL (ditolak bukan oleh trigger: %)', sqlerrm;
    end if;
  end;
  -- Manipulasi satu kolom (kolom lain benar) — masing-masing HARUS ditolak.
  -- S-D2-col-price: service_price=99999.
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd44', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 99999, 5000, 105000, 10500, 94500, 'cash');
    insert into public._uji_security_results values ('S-D2-col-price', 'GAGAL', 'service_price=99999 tidak ditolak');
    raise notice 'S-D2-col-price: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%harga booking tidak sesuai%' then
      insert into public._uji_security_results values ('S-D2-col-price', 'LOLOS', 'ditolak trigger harga');
      raise notice 'S-D2-col-price: LOLOS (ditolak trigger)';
    else
      insert into public._uji_security_results values ('S-D2-col-price', 'GAGAL', 'ditolak tapi bukan oleh trigger harga: ' || left(sqlerrm, 100));
      raise notice 'S-D2-col-price: GAGAL (ditolak bukan oleh trigger: %)', sqlerrm;
    end if;
  end;
  -- S-D2-col-fee: service_fee=0 (kolom lain benar).
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd45', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 105000, 10500, 94500, 'cash');
    insert into public._uji_security_results values ('S-D2-col-fee', 'GAGAL', 'service_fee=0 tidak ditolak');
    raise notice 'S-D2-col-fee: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%harga booking tidak sesuai%' then
      insert into public._uji_security_results values ('S-D2-col-fee', 'LOLOS', 'ditolak trigger harga');
      raise notice 'S-D2-col-fee: LOLOS (ditolak trigger)';
    else
      insert into public._uji_security_results values ('S-D2-col-fee', 'GAGAL', 'ditolak tapi bukan oleh trigger harga: ' || left(sqlerrm, 100));
      raise notice 'S-D2-col-fee: GAGAL (ditolak bukan oleh trigger: %)', sqlerrm;
    end if;
  end;
  -- S-D2-col-total: total_price=100000 (kolom lain benar).
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd46', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 5000, 100000, 10500, 94500, 'cash');
    insert into public._uji_security_results values ('S-D2-col-total', 'GAGAL', 'total_price=100000 tidak ditolak');
    raise notice 'S-D2-col-total: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%harga booking tidak sesuai%' then
      insert into public._uji_security_results values ('S-D2-col-total', 'LOLOS', 'ditolak trigger harga');
      raise notice 'S-D2-col-total: LOLOS (ditolak trigger)';
    else
      insert into public._uji_security_results values ('S-D2-col-total', 'GAGAL', 'ditolak tapi bukan oleh trigger harga: ' || left(sqlerrm, 100));
      raise notice 'S-D2-col-total: GAGAL (ditolak bukan oleh trigger: %)', sqlerrm;
    end if;
  end;
  -- S-D2-col-comm: commission_amount=10000 (kolom lain benar).
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd47', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 5000, 105000, 10000, 94500, 'cash');
    insert into public._uji_security_results values ('S-D2-col-comm', 'GAGAL', 'commission_amount=10000 tidak ditolak');
    raise notice 'S-D2-col-comm: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%harga booking tidak sesuai%' then
      insert into public._uji_security_results values ('S-D2-col-comm', 'LOLOS', 'ditolak trigger harga');
      raise notice 'S-D2-col-comm: LOLOS (ditolak trigger)';
    else
      insert into public._uji_security_results values ('S-D2-col-comm', 'GAGAL', 'ditolak tapi bukan oleh trigger harga: ' || left(sqlerrm, 100));
      raise notice 'S-D2-col-comm: GAGAL (ditolak bukan oleh trigger: %)', sqlerrm;
    end if;
  end;
  -- S-D2-col-partner: partner_amount=90000 (kolom lain benar).
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd48', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 5000, 105000, 10500, 90000, 'cash');
    insert into public._uji_security_results values ('S-D2-col-partner', 'GAGAL', 'partner_amount=90000 tidak ditolak');
    raise notice 'S-D2-col-partner: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%harga booking tidak sesuai%' then
      insert into public._uji_security_results values ('S-D2-col-partner', 'LOLOS', 'ditolak trigger harga');
      raise notice 'S-D2-col-partner: LOLOS (ditolak trigger)';
    else
      insert into public._uji_security_results values ('S-D2-col-partner', 'GAGAL', 'ditolak tapi bukan oleh trigger harga: ' || left(sqlerrm, 100));
      raise notice 'S-D2-col-partner: GAGAL (ditolak bukan oleh trigger: %)', sqlerrm;
    end if;
  end;
  -- S-D2-upd-auth: UPDATE service_price/total_price sebagai authenticated
  -- (pemilik booking fixture ...1) HARUS ditolak. Tidak ada policy
  -- bookings_update, jadi RLS menolak dengan 0 baris (tanpa exception);
  -- bila policy kelak ditambah, guard_bookings_update yang menolak
  -- (exception) — keduanya diterima sebagai "ditolak", yang GAGAL hanya
  -- bila nilai BERUBAH.
  declare
    v_n int;
    v_ok boolean := true;
  begin
    begin
      update public.bookings set service_price = 1 where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
      get diagnostics v_n = row_count;
      if v_n <> 0 then v_ok := false; end if;
    exception when others then
      if sqlerrm not like '%hanya diubah lewat transition_booking%' then v_ok := false; end if;
    end;
    begin
      update public.bookings set total_price = 1 where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
      get diagnostics v_n = row_count;
      if v_n <> 0 then v_ok := false; end if;
    exception when others then
      if sqlerrm not like '%hanya diubah lewat transition_booking%' then v_ok := false; end if;
    end;
    if v_ok and (select service_price = 100000 and total_price = 100000 from public.bookings where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1') then
      insert into public._uji_security_results values ('S-D2-upd-auth', 'LOLOS', 'UPDATE harga sebagai authenticated ditolak (0 baris / guard), nilai tetap 100000/100000');
      raise notice 'S-D2-upd-auth: LOLOS (ditolak, nilai tidak berubah)';
    else
      insert into public._uji_security_results values ('S-D2-upd-auth', 'GAGAL', 'UPDATE harga sebagai authenticated mengubah nilai / ditolak bukan oleh RLS-guard');
      raise notice 'S-D2-upd-auth: GAGAL';
    end if;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
-- S-D2-upd-svc: UPDATE service_price/total_price sebagai service_role HARUS
-- ditolak — kini di DUA lapis (FASE 1 C-H1): (1) GRANT: §16 TIDAK memberi
-- service_role hak UPDATE atas bookings sama sekali, sehingga UPDATE gagal
-- 42501 'permission denied for table bookings' SEBELUM mencapai trigger;
-- (2) GUARD: guard_bookings_update tetap menolak perubahan harga bila
-- trigger tercapai (diuji sebagai postgres, lapis kedua). Bila salah satu
-- lapis hilang, tes ini GAGAL: grant UPDATE ditambahkan kembali -> lapis
-- (1) gagal; guard dihapus -> lapis (2) gagal. (Sebelumnya, sebelum §16,
-- lapis (1) belum ada karena harness 3b memberi grant blanket — tes lama
-- hanya menguji guard; revisi ini BUKAN pelonggaran, melainkan pengetatan.)
set session authorization service_role;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '{"role":"service_role"}', false);
do $$
declare
  v_svc_ok boolean := true;
begin
  begin
    update public.bookings set service_price = 1 where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
    v_svc_ok := false;
    raise notice 'S-D2-upd-svc service_price: TIDAK ditolak (grant/guard hilang!)';
  exception when others then
    if sqlstate = '42501' and sqlerrm like '%permission denied for table bookings%' then
      raise notice 'S-D2-upd-svc service_price: LOLOS (ditolak 42501 grant)';
    else
      v_svc_ok := false;
      raise notice 'S-D2-upd-svc service_price: ditolak tapi bukan 42501 grant: %', sqlerrm;
    end if;
  end;
  begin
    update public.bookings set total_price = 1 where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
    v_svc_ok := false;
    raise notice 'S-D2-upd-svc total_price: TIDAK ditolak (grant/guard hilang!)';
  exception when others then
    if sqlstate = '42501' and sqlerrm like '%permission denied for table bookings%' then
      raise notice 'S-D2-upd-svc total_price: LOLOS (ditolak 42501 grant)';
    else
      v_svc_ok := false;
      raise notice 'S-D2-upd-svc total_price: ditolak tapi bukan 42501 grant: %', sqlerrm;
    end if;
  end;
  perform set_config('sewaan.d2upd_svc_ok', v_svc_ok::text, false);
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
do $$
declare
  v_guard_ok boolean := false;
  v_svc_ok boolean := coalesce(current_setting('sewaan.d2upd_svc_ok', true) = 'true', false);
begin
  begin
    update public.bookings set service_price = 1 where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1';
    raise notice 'S-D2-upd-svc guard: update harga sebagai postgres TIDAK ditolak (guard hilang!)';
  exception when others then
    if sqlstate = 'P0001' and sqlerrm like '%hanya diubah lewat transition_booking%' then
      v_guard_ok := true;
      raise notice 'S-D2-upd-svc guard: LOLOS (ditolak guard P0001)';
    else
      raise notice 'S-D2-upd-svc guard: ditolak tapi bukan oleh guard: %', sqlerrm;
    end if;
  end;
  if v_svc_ok and v_guard_ok
     and (select service_price = 100000 and total_price = 100000 from public.bookings where id = 'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaa1') then
    insert into public._uji_security_results values ('S-D2-upd-svc', 'LOLOS', 'UPDATE harga sebagai service_role ditolak 42501 (grant §16, lapis 1) + guard_bookings_update tetap menolak sebagai postgres (lapis 2), nilai tetap 100000/100000');
    raise notice 'S-D2-upd-svc: LOLOS (dua lapis)';
  else
    insert into public._uji_security_results values ('S-D2-upd-svc', 'GAGAL', format('lapis grant service_role=%s, lapis guard postgres=%s (nilai/penolakan tidak sesuai)', v_svc_ok, v_guard_ok));
    raise notice 'S-D2-upd-svc: GAGAL (grant=%s, guard=%s)', v_svc_ok, v_guard_ok;
  end if;
end $$;
select set_config('sewaan.d2upd_svc_ok', '', false);
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
-- Kembalikan fee/rate ke nilai simpanan + verifikasi (S-D2-restore).
update public.platform_settings set value = current_setting('sewaan.test_fee_saved', true) where key = 'service_fee_default';
update public.platform_settings set value = current_setting('sewaan.test_rate_saved', true) where key = 'commission_rate_percent';
do $$
begin
  if (select value from public.platform_settings where key = 'service_fee_default') = current_setting('sewaan.test_fee_saved', true)
     and (select value from public.platform_settings where key = 'commission_rate_percent') = current_setting('sewaan.test_rate_saved', true) then
    insert into public._uji_security_results values ('S-D2-restore', 'LOLOS', format('fee/rate dikembalikan ke simpanan (%s/%s)', current_setting('sewaan.test_fee_saved', true), current_setting('sewaan.test_rate_saved', true)));
    raise notice 'S-D2-restore: LOLOS';
  else
    insert into public._uji_security_results values ('S-D2-restore', 'GAGAL', 'fee/rate TIDAK kembali ke simpanan — uji lain bisa rusak!');
    raise notice 'S-D2-restore: GAGAL (nilai tidak kembali!)';
  end if;
end $$;
-- (c) S-D2-sync: rate berubah antara INSERT (snapshot rate 0) dan completed
-- (rate 10%) -> bookings HARUS diselaraskan dengan baris commissions.
set session authorization authenticated;
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
declare
  v_pid uuid;
  v_psid uuid;
begin
  select v.id, ps.id into v_pid, v_psid
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
   where v.display_name = 'Mitra Uji Bersih'
     and ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji');
  begin
    insert into public.bookings
      (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
    values ('dddddddd-dddd-dddd-dddd-dddddddddd51', '11111111-1111-1111-1111-111111111111', v_pid, v_psid,
      'Jl. Tes', now() + interval '2 hours', 100000, 0, 100000, 0, 100000, 'cash');
    raise notice 'S-D2-sync INSERT booking (snapshot rate 0): LOLOS';
  exception when others then
    insert into public._uji_security_results values ('S-D2-sync', 'GAGAL', 'INSERT booking sync ditolak: ' || left(sqlerrm, 100));
    raise notice 'S-D2-sync INSERT: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
update public.platform_settings set value = '10' where key = 'commission_rate_percent';
select set_config('sewaan.test_uid', '22222222-2222-2222-2222-222222222222', false);
set session authorization authenticated;
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);
do $$
begin
  begin
    perform public.transition_booking('dddddddd-dddd-dddd-dddd-dddddddddd51', 'accepted', '22222222-2222-2222-2222-222222222222', null);
    perform public.transition_booking('dddddddd-dddd-dddd-dddd-dddddddddd51', 'on_the_way', '22222222-2222-2222-2222-222222222222', null);
    perform public.transition_booking('dddddddd-dddd-dddd-dddd-dddddddddd51', 'in_progress', '22222222-2222-2222-2222-222222222222', null);
    perform public.transition_booking('dddddddd-dddd-dddd-dddd-dddddddddd51', 'completed', '22222222-2222-2222-2222-222222222222', null);
    raise notice 'S-D2-sync transisi sampai completed: LOLOS';
  exception when others then
    insert into public._uji_security_results values ('S-D2-sync', 'GAGAL', 'transisi sync ditolak: ' || left(sqlerrm, 100));
    raise notice 'S-D2-sync transisi: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset session authorization;
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);
update public.platform_settings set value = current_setting('sewaan.test_rate_saved', true) where key = 'commission_rate_percent';
do $$
declare
  v_c record;
  v_b record;
begin
  select rate_percent, commission_amount, partner_amount into v_c
    from public.commissions where booking_id = 'dddddddd-dddd-dddd-dddd-dddddddddd51';
  select status, commission_amount, partner_amount into v_b
    from public.bookings where id = 'dddddddd-dddd-dddd-dddd-dddddddddd51';
  if v_b.status = 'completed' and v_c.rate_percent = 10 and v_c.commission_amount = 10000
     and v_c.partner_amount = 90000
     and v_b.commission_amount = v_c.commission_amount
     and v_b.partner_amount = v_c.partner_amount then
    insert into public._uji_security_results values ('S-D2-sync', 'LOLOS', 'rate berubah 0->10 antara INSERT dan completed: commissions 10%/10000/90000, bookings diselaraskan 10000/90000 (snapshot lama 0/100000 tertimpa)');
    raise notice 'S-D2-sync: LOLOS (bookings selaras commissions)';
  else
    insert into public._uji_security_results values ('S-D2-sync', 'GAGAL', format('status=%s, commissions=%s/%s/%s, bookings=%s/%s (harap completed, 10/10000/90000, selaras)', v_b.status, v_c.rate_percent, v_c.commission_amount, v_c.partner_amount, v_b.commission_amount, v_b.partner_amount));
    raise notice 'S-D2-sync: GAGAL';
  end if;
end $$;
-- Verifikasi akhir: fee/rate kembali ke simpanan (S-D2-restore-final).
do $$
begin
  if (select value from public.platform_settings where key = 'service_fee_default') = current_setting('sewaan.test_fee_saved', true)
     and (select value from public.platform_settings where key = 'commission_rate_percent') = current_setting('sewaan.test_rate_saved', true) then
    insert into public._uji_security_results values ('S-D2-restore-final', 'LOLOS', format('akhir blok: fee=%s rate=%s (sesuai simpanan)', current_setting('sewaan.test_fee_saved', true), current_setting('sewaan.test_rate_saved', true)));
    raise notice 'S-D2-restore-final: LOLOS';
  else
    insert into public._uji_security_results values ('S-D2-restore-final', 'GAGAL', 'akhir blok: fee/rate TIDAK sesuai simpanan!');
    raise notice 'S-D2-restore-final: GAGAL';
  end if;
end $$;
select set_config('sewaan.test_fee_saved', '', false);
select set_config('sewaan.test_rate_saved', '', false);
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

\echo '--- S-A3-all (P2): search_path="" dipin untuk SEMUA fungsi yang wajib (bukan hanya SECURITY DEFINER) ---'
-- Daftar fungsi diekstrak dari 0008 (grep 'create or replace function
-- public.' di 0008_security_remediation.sql): 25 fungsi — is_service_role,
-- actor_id, actor_role, is_admin, is_internal, guard_payments_proof_update,
-- transition_booking, get_commission_rate, generate_booking_code,
-- assign_booking_code, notify_user, refresh_partner_rating,
-- reviews_rating_trigger, bookings_counter_trigger,
-- auto_cancel_stale_pending, check_tile_rate_limit (asal 0007, dipin ulang
-- di 0008 §7), set_updated_at, guard_users_role_change,
-- guard_customer_profile_counters, guard_partner_profile_fields,
-- guard_bookings_update, guard_bookings_price_insert,
-- guard_notifications_update, guard_payout_account_verified,
-- guard_users_insert — DITAMBAH verify_payment_proof (RPC baru dari P0
-- untuk confirm-manual-payment) + confirm_manual_payment (RPC
-- transaksional A-H1, FASE 1) + require_paid_before_completed (helper
-- E-H1, FASE 1). Total 28. Bila ada fungsi yang belum ada
-- ATAU tidak dipin, tes GAGAL dan namanya dilaporkan eksplisit — jangan
-- sembunyikan (S-A3 kini memeriksa 9 SECURITY DEFINER + S-A3b
-- check_tile_rate_limit; keduanya tetap dipertahankan sebagai kontrol
-- yang lebih sempit).
do $$
declare
  v_expected text[] := array[
    'is_service_role', 'actor_id', 'actor_role', 'is_admin', 'is_internal',
    'guard_payments_proof_update', 'transition_booking', 'get_commission_rate',
    'generate_booking_code', 'assign_booking_code', 'notify_user',
    'refresh_partner_rating', 'reviews_rating_trigger', 'bookings_counter_trigger',
    'auto_cancel_stale_pending', 'check_tile_rate_limit', 'set_updated_at',
    'guard_users_role_change', 'guard_customer_profile_counters',
    'guard_partner_profile_fields', 'guard_bookings_update',
    'guard_bookings_price_insert', 'guard_notifications_update',
    'guard_payout_account_verified', 'guard_users_insert',
    'verify_payment_proof', 'confirm_manual_payment',
    'require_paid_before_completed'];
  v_missing text[];
  v_unpinned text[];
begin
  select array_agg(u.f) into v_missing from unnest(v_expected) as u(f)
   where not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                      where n.nspname = 'public' and p.proname = u.f);
  select array_agg(p.proname order by p.proname) into v_unpinned
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname = any (v_expected)
     and not coalesce('search_path=""' = any (p.proconfig), false);
  if v_missing is null and v_unpinned is null then
    insert into public._uji_security_results values ('S-A3-all', 'LOLOS', '28/28 fungsi wajib search_path="" (25 dari 0008 + verify_payment_proof + confirm_manual_payment + require_paid_before_completed)');
    raise notice 'S-A3-all search_path semua fungsi: LOLOS (28/28)';
  else
    insert into public._uji_security_results values ('S-A3-all', 'GAGAL', format('fungsi belum ada: %s; fungsi tidak dipin search_path="": %s',
      coalesce(array_to_string(v_missing, ', '), '-'), coalesce(array_to_string(v_unpinned, ', '), '-')));
    raise notice 'S-A3-all: GAGAL (hilang: %s; tidak dipin: %s)', v_missing, v_unpinned;
  end if;
end $$;

-- ============================================================================
-- FRAGMEN TES — S-GRANT-01..S-GRANT-34 (temuan C-H1, 6 Des 2026).
-- Ditempel koordinator ke supabase/tests/test_security_0008.sql, tepat
-- SEBELUM bagian '--- RINGKASAN UJI KEAMANAN 0008 ---' (akhir file).
-- Format insert/notice SAMA seperti tes lain di file itu; hasil masuk
-- public._uji_security_results (dibuat di awal file itu).
--
-- CARA KERJA: has_table_privilege(peran, tabel, operasi) memeriksa GRANT
-- (bukan RLS) — dapat dipanggil dari sesi superuser postgres tanpa
-- SET SESSION AUTHORIZATION. Tes positif HARUS true bila §16 diterapkan;
-- tes negatif HARUS false.
--
-- PERILAKU YANG DIHARAPKAN TANPA §16 (bukti tes ini mendeteksi C-H1):
--   S-GRANT-01..18 (service_role atas tabel Edge Function) GAGAL semua
--   — service_role tidak punya GRANT tabel apa pun di 0001–0008.
--   S-GRANT-19..24 (authenticated atas 0005/0003) GAGAL — tabel dibuat
--   setelah blanket 0002:56.
--   S-GRANT-25 LOLOS bahkan tanpa §16 (SELECT platform_settings sudah
--   ada di 0008:983) — ini regression guard, bukan detektor §16.
--   S-GRANT-26..34 (negatif) LOLOS dengan maupun tanpa §16 — mereka
--   mengunci scope agar §16 tidak melebar di revisi berikut.
--
-- YANG SENGAJA TIDAK DIUJI (dan alasannya — jangan tambahkan tanpa
-- membaca ini):
--   * "anon TIDAK punya INSERT/UPDATE/DELETE atas payments/commissions/
--     users": TIDAK BENAR sebagai has_table_privilege — blanket 0002:56
--     memberi anon keempat operasi atas 18 tabel 0001. Penegak atas
--     anon hari ini adalah RLS + guard trigger, BUKAN grant; tes RLS
--     yang sudah ada (test_rls.sql + seri S-*) yang membuktikannya.
--     Menulis tes negatif itu akan GAGAL dengan benar dan menyesatkan.
--   * "service_role TIDAK punya SELECT atas storage.objects": TIDAK
--     BENAR secara lokal — setup_stubs.sql memberi SELECT/INSERT/
--     UPDATE/DELETE atas storage.objects ke anon/authenticated/
--     service_role (meniru default Supabase). §16 memang TIDAK memberi
--     grant storage apa pun karena tidak dibutuhkan (verify_payment_proof
--     SECURITY DEFINER membaca sebagai owner postgres) — tetapi stub
--     membuat tes negatif itu tidak dapat ditulis di harness ini.
--
-- DAMPAK GERBANG: 34 tes baru -> total test_security_0008.sql menjadi
--   121 + 34 = 155 tes. Lantai gerbang 8b di run_local_tests.sh (saat ini
--   98) MASIH LOLOS, tetapi koordinator/D-H1 sebaiknya menaikkan lantai
--   ke 155 eksak agar penghapusan diam-diam ikut tertangkap (temuan D-H1).
-- ============================================================================

\echo '--- S-GRANT: matriks GRANT least-privilege C-H1 (§16) ---'

-- ============ A. service_role — positif (dipakai Edge Functions) ============

\echo '--- S-GRANT-01: service_role SELECT users (getAuthedUser) ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.users', 'SELECT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-01', 'LOLOS', 'service_role SELECT users (getAuthedUser, _shared/supabase.ts:40)');
    raise notice 'S-GRANT-01 service_role SELECT users: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-01', 'GAGAL', 'service_role TIDAK punya SELECT users — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-01 service_role SELECT users: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-02: service_role UPDATE users (admin-set-role) ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.users', 'UPDATE');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-02', 'LOLOS', 'service_role UPDATE users (admin-set-role/index.ts:83)');
    raise notice 'S-GRANT-02 service_role UPDATE users: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-02', 'GAGAL', 'service_role TIDAK punya UPDATE users — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-02 service_role UPDATE users: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-03: service_role SELECT bookings ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.bookings', 'SELECT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-03', 'LOLOS', 'service_role SELECT bookings (create-payment:50, xendit-webhook:88, confirm-manual-payment:227)');
    raise notice 'S-GRANT-03 service_role SELECT bookings: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-03', 'GAGAL', 'service_role TIDAK punya SELECT bookings — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-03 service_role SELECT bookings: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-04: service_role SELECT payments ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.payments', 'SELECT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-04', 'LOLOS', 'service_role SELECT payments (create-payment:65, xendit-webhook:47, request-refund:29, request-payout:61, confirm-manual-payment:203)');
    raise notice 'S-GRANT-04 service_role SELECT payments: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-04', 'GAGAL', 'service_role TIDAK punya SELECT payments — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-04 service_role SELECT payments: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-05: service_role INSERT payments ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.payments', 'INSERT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-05', 'LOLOS', 'service_role INSERT payments (create-payment/index.ts:103)');
    raise notice 'S-GRANT-05 service_role INSERT payments: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-05', 'GAGAL', 'service_role TIDAK punya INSERT payments — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-05 service_role INSERT payments: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-06: service_role UPDATE payments ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.payments', 'UPDATE');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-06', 'LOLOS', 'service_role UPDATE payments (xendit-webhook:79,104; request-refund:64; confirm-manual-payment:363)');
    raise notice 'S-GRANT-06 service_role UPDATE payments: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-06', 'GAGAL', 'service_role TIDAK punya UPDATE payments — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-06 service_role UPDATE payments: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-07: service_role SELECT payment_events ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.payment_events', 'SELECT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-07', 'LOLOS', 'service_role SELECT payment_events (xendit-webhook/index.ts:60, cek duplikat)');
    raise notice 'S-GRANT-07 service_role SELECT payment_events: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-07', 'GAGAL', 'service_role TIDAK punya SELECT payment_events — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-07 service_role SELECT payment_events: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-08: service_role INSERT payment_events ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.payment_events', 'INSERT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-08', 'LOLOS', 'service_role INSERT payment_events (create-payment:118, xendit-webhook:70,80,105, request-refund:65, confirm-manual-payment:404)');
    raise notice 'S-GRANT-08 service_role INSERT payment_events: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-08', 'GAGAL', 'service_role TIDAK punya INSERT payment_events — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-08 service_role INSERT payment_events: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-09: service_role INSERT notifications ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.notifications', 'INSERT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-09', 'LOLOS', 'service_role INSERT notifications (send-notification:56, xendit-webhook:93, confirm-manual-payment:424)');
    raise notice 'S-GRANT-09 service_role INSERT notifications: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-09', 'GAGAL', 'service_role TIDAK punya INSERT notifications — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-09 service_role INSERT notifications: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-10: service_role UPDATE notifications ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.notifications', 'UPDATE');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-10', 'LOLOS', 'service_role UPDATE notifications (send-notification/index.ts:75, push_error)');
    raise notice 'S-GRANT-10 service_role UPDATE notifications: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-10', 'GAGAL', 'service_role TIDAK punya UPDATE notifications — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-10 service_role UPDATE notifications: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-11: service_role SELECT commissions ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.commissions', 'SELECT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-11', 'LOLOS', 'service_role SELECT commissions (request-payout/index.ts:35)');
    raise notice 'S-GRANT-11 service_role SELECT commissions: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-11', 'GAGAL', 'service_role TIDAK punya SELECT commissions — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-11 service_role SELECT commissions: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-12: service_role UPDATE commissions ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.commissions', 'UPDATE');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-12', 'LOLOS', 'service_role UPDATE commissions (request-payout/index.ts:117)');
    raise notice 'S-GRANT-12 service_role UPDATE commissions: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-12', 'GAGAL', 'service_role TIDAK punya UPDATE commissions — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-12 service_role UPDATE commissions: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-13: service_role SELECT partner_payout_accounts ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.partner_payout_accounts', 'SELECT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-13', 'LOLOS', 'service_role SELECT partner_payout_accounts (request-payout/index.ts:84)');
    raise notice 'S-GRANT-13 service_role SELECT partner_payout_accounts: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-13', 'GAGAL', 'service_role TIDAK punya SELECT partner_payout_accounts — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-13 service_role SELECT partner_payout_accounts: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-14: service_role INSERT admin_activity_logs ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.admin_activity_logs', 'INSERT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-14', 'LOLOS', 'service_role INSERT admin_activity_logs (admin-set-role:109, request-refund:71, request-payout:121, confirm-manual-payment:124,415)');
    raise notice 'S-GRANT-14 service_role INSERT admin_activity_logs: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-14', 'GAGAL', 'service_role TIDAK punya INSERT admin_activity_logs — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-14 service_role INSERT admin_activity_logs: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-15: service_role SELECT tile_rate_limits ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.tile_rate_limits', 'SELECT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-15', 'LOLOS', 'service_role SELECT tile_rate_limits (RPC check_tile_rate_limit, invoker, 0007)');
    raise notice 'S-GRANT-15 service_role SELECT tile_rate_limits: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-15', 'GAGAL', 'service_role TIDAK punya SELECT tile_rate_limits — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-15 service_role SELECT tile_rate_limits: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-16: service_role INSERT tile_rate_limits ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.tile_rate_limits', 'INSERT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-16', 'LOLOS', 'service_role INSERT tile_rate_limits (UPSERT 0007:70)');
    raise notice 'S-GRANT-16 service_role INSERT tile_rate_limits: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-16', 'GAGAL', 'service_role TIDAK punya INSERT tile_rate_limits — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-16 service_role INSERT tile_rate_limits: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-17: service_role UPDATE tile_rate_limits ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.tile_rate_limits', 'UPDATE');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-17', 'LOLOS', 'service_role UPDATE tile_rate_limits (ON CONFLICT DO UPDATE 0007:73)');
    raise notice 'S-GRANT-17 service_role UPDATE tile_rate_limits: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-17', 'GAGAL', 'service_role TIDAK punya UPDATE tile_rate_limits — §16 belum diterapkan (C-H1)');
    raise notice 'S-GRANT-17 service_role UPDATE tile_rate_limits: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-18: service_role DELETE tile_rate_limits ---'
do $$
declare
  v_ok boolean := has_table_privilege('service_role', 'public.tile_rate_limits', 'DELETE');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-18', 'LOLOS', 'service_role DELETE tile_rate_limits (cleanup oportunistik 0007:87)');
    raise notice 'S-GRANT-18 service_role DELETE tile_rate_limits: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-18', 'GAGAL', 'service_role TIDAK punya DELETE tile_rate_limits — §16 belum diterapkan (C-H1); tanpa ini RPC gagal 42501 saat cleanup terpicu');
    raise notice 'S-GRANT-18 service_role DELETE tile_rate_limits: GAGAL';
  end if;
end $$;

-- ============ B. authenticated — positif (tabel 0003+, selaras RLS) ============

\echo '--- S-GRANT-19: authenticated SELECT partner_payout_accounts ---'
do $$
declare
  v_ok boolean := has_table_privilege('authenticated', 'public.partner_payout_accounts', 'SELECT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-19', 'LOLOS', 'authenticated SELECT partner_payout_accounts (policy 0005 payout_accounts_select)');
    raise notice 'S-GRANT-19 authenticated SELECT partner_payout_accounts: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-19', 'GAGAL', 'authenticated TIDAK punya SELECT partner_payout_accounts — §16 belum diterapkan (tabel 0005 tanpa grant)');
    raise notice 'S-GRANT-19 authenticated SELECT partner_payout_accounts: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-20: authenticated INSERT partner_payout_accounts ---'
do $$
declare
  v_ok boolean := has_table_privilege('authenticated', 'public.partner_payout_accounts', 'INSERT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-20', 'LOLOS', 'authenticated INSERT partner_payout_accounts (policy 0005 payout_accounts_insert)');
    raise notice 'S-GRANT-20 authenticated INSERT partner_payout_accounts: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-20', 'GAGAL', 'authenticated TIDAK punya INSERT partner_payout_accounts — §16 belum diterapkan (tabel 0005 tanpa grant)');
    raise notice 'S-GRANT-20 authenticated INSERT partner_payout_accounts: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-21: authenticated UPDATE partner_payout_accounts ---'
do $$
declare
  v_ok boolean := has_table_privilege('authenticated', 'public.partner_payout_accounts', 'UPDATE');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-21', 'LOLOS', 'authenticated UPDATE partner_payout_accounts (policy 0005 payout_accounts_update)');
    raise notice 'S-GRANT-21 authenticated UPDATE partner_payout_accounts: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-21', 'GAGAL', 'authenticated TIDAK punya UPDATE partner_payout_accounts — §16 belum diterapkan (tabel 0005 tanpa grant)');
    raise notice 'S-GRANT-21 authenticated UPDATE partner_payout_accounts: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-22: authenticated INSERT platform_settings ---'
do $$
declare
  v_ok boolean := has_table_privilege('authenticated', 'public.platform_settings', 'INSERT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-22', 'LOLOS', 'authenticated INSERT platform_settings (policy 0003 platform_settings_admin_all)');
    raise notice 'S-GRANT-22 authenticated INSERT platform_settings: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-22', 'GAGAL', 'authenticated TIDAK punya INSERT platform_settings — §16 belum diterapkan (policy admin tidak bisa berlaku)');
    raise notice 'S-GRANT-22 authenticated INSERT platform_settings: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-23: authenticated UPDATE platform_settings ---'
do $$
declare
  v_ok boolean := has_table_privilege('authenticated', 'public.platform_settings', 'UPDATE');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-23', 'LOLOS', 'authenticated UPDATE platform_settings (policy 0003 platform_settings_admin_all)');
    raise notice 'S-GRANT-23 authenticated UPDATE platform_settings: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-23', 'GAGAL', 'authenticated TIDAK punya UPDATE platform_settings — §16 belum diterapkan (policy admin tidak bisa berlaku)');
    raise notice 'S-GRANT-23 authenticated UPDATE platform_settings: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-24: authenticated DELETE platform_settings ---'
do $$
declare
  v_ok boolean := has_table_privilege('authenticated', 'public.platform_settings', 'DELETE');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-24', 'LOLOS', 'authenticated DELETE platform_settings (policy 0003 platform_settings_admin_all, FOR ALL)');
    raise notice 'S-GRANT-24 authenticated DELETE platform_settings: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-24', 'GAGAL', 'authenticated TIDAK punya DELETE platform_settings — §16 belum diterapkan (policy admin tidak bisa berlaku)');
    raise notice 'S-GRANT-24 authenticated DELETE platform_settings: GAGAL';
  end if;
end $$;

-- ============ C. anon — restatement (regression guard) ============

\echo '--- S-GRANT-25: anon SELECT platform_settings (0008:983) ---'
do $$
declare
  v_ok boolean := has_table_privilege('anon', 'public.platform_settings', 'SELECT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-25', 'LOLOS', 'anon SELECT platform_settings (0008:983, direstatement §16)');
    raise notice 'S-GRANT-25 anon SELECT platform_settings: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-25', 'GAGAL', 'anon TIDAK punya SELECT platform_settings — grant 0008:983 hilang');
    raise notice 'S-GRANT-25 anon SELECT platform_settings: GAGAL';
  end if;
end $$;

-- ============ D. Negatif — §16 tidak melebar ============

\echo '--- S-GRANT-26: anon TIDAK punya INSERT partner_payout_accounts ---'
do $$
declare
  v_ok boolean := not has_table_privilege('anon', 'public.partner_payout_accounts', 'INSERT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-26', 'LOLOS', 'anon TIDAK punya INSERT partner_payout_accounts (tanpa policy anon)');
    raise notice 'S-GRANT-26 anon tanpa INSERT partner_payout_accounts: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-26', 'GAGAL', 'anon PUNYA INSERT partner_payout_accounts — §16 melebar / blanket grant baru');
    raise notice 'S-GRANT-26 anon tanpa INSERT partner_payout_accounts: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-27: anon TIDAK punya SELECT tile_rate_limits ---'
do $$
declare
  v_ok boolean := not has_table_privilege('anon', 'public.tile_rate_limits', 'SELECT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-27', 'LOLOS', 'anon TIDAK punya SELECT tile_rate_limits (hanya service_role via RPC)');
    raise notice 'S-GRANT-27 anon tanpa SELECT tile_rate_limits: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-27', 'GAGAL', 'anon PUNYA SELECT tile_rate_limits — §16 melebar / RLS tanpa policy tertembus grant');
    raise notice 'S-GRANT-27 anon tanpa SELECT tile_rate_limits: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-28: authenticated TIDAK punya INSERT tile_rate_limits ---'
do $$
declare
  v_ok boolean := not has_table_privilege('authenticated', 'public.tile_rate_limits', 'INSERT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-28', 'LOLOS', 'authenticated TIDAK punya INSERT tile_rate_limits (RPC hanya service_role, 0007)');
    raise notice 'S-GRANT-28 authenticated tanpa INSERT tile_rate_limits: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-28', 'GAGAL', 'authenticated PUNYA INSERT tile_rate_limits — §16 melebar');
    raise notice 'S-GRANT-28 authenticated tanpa INSERT tile_rate_limits: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-29: service_role TIDAK punya DELETE payments ---'
do $$
declare
  v_ok boolean := not has_table_privilege('service_role', 'public.payments', 'DELETE');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-29', 'LOLOS', 'service_role TIDAK punya DELETE payments (tidak ada handler yang menghapus payment)');
    raise notice 'S-GRANT-29 service_role tanpa DELETE payments: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-29', 'GAGAL', 'service_role PUNYA DELETE payments — §16 melebar');
    raise notice 'S-GRANT-29 service_role tanpa DELETE payments: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-30: service_role TIDAK punya INSERT bookings ---'
do $$
declare
  v_ok boolean := not has_table_privilege('service_role', 'public.bookings', 'INSERT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-30', 'LOLOS', 'service_role TIDAK punya INSERT bookings (booking hanya lewat RLS authenticated + transition_booking definer)');
    raise notice 'S-GRANT-30 service_role tanpa INSERT bookings: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-30', 'GAGAL', 'service_role PUNYA INSERT bookings — §16 melebar');
    raise notice 'S-GRANT-30 service_role tanpa INSERT bookings: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-31: service_role TIDAK punya DELETE users ---'
do $$
declare
  v_ok boolean := not has_table_privilege('service_role', 'public.users', 'DELETE');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-31', 'LOLOS', 'service_role TIDAK punya DELETE users (tidak ada handler yang menghapus user)');
    raise notice 'S-GRANT-31 service_role tanpa DELETE users: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-31', 'GAGAL', 'service_role PUNYA DELETE users — §16 melebar');
    raise notice 'S-GRANT-31 service_role tanpa DELETE users: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-32: service_role TIDAK punya SELECT categories ---'
do $$
declare
  v_ok boolean := not has_table_privilege('service_role', 'public.categories', 'SELECT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-32', 'LOLOS', 'service_role TIDAK punya SELECT categories (tidak dipakai handler mana pun)');
    raise notice 'S-GRANT-32 service_role tanpa SELECT categories: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-32', 'GAGAL', 'service_role PUNYA SELECT categories — §16 melebar / blanket grant masih hidup');
    raise notice 'S-GRANT-32 service_role tanpa SELECT categories: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-33: service_role TIDAK punya SELECT platform_settings ---'
do $$
declare
  v_ok boolean := not has_table_privilege('service_role', 'public.platform_settings', 'SELECT');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-33', 'LOLOS', 'service_role TIDAK punya SELECT platform_settings (tidak ada handler yang membacanya via serviceClient; transition_booking membacanya sebagai owner definer)');
    raise notice 'S-GRANT-33 service_role tanpa SELECT platform_settings: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-33', 'GAGAL', 'service_role PUNYA SELECT platform_settings — §16 melebar');
    raise notice 'S-GRANT-33 service_role tanpa SELECT platform_settings: GAGAL';
  end if;
end $$;

\echo '--- S-GRANT-34: authenticated TIDAK punya DELETE partner_payout_accounts ---'
do $$
declare
  v_ok boolean := not has_table_privilege('authenticated', 'public.partner_payout_accounts', 'DELETE');
begin
  if v_ok then
    insert into public._uji_security_results values ('S-GRANT-34', 'LOLOS', 'authenticated TIDAK punya DELETE partner_payout_accounts (tidak ada policy DELETE di 0005)');
    raise notice 'S-GRANT-34 authenticated tanpa DELETE partner_payout_accounts: LOLOS';
  else
    insert into public._uji_security_results values ('S-GRANT-34', 'GAGAL', 'authenticated PUNYA DELETE partner_payout_accounts — §16 melebar');
    raise notice 'S-GRANT-34 authenticated tanpa DELETE partner_payout_accounts: GAGAL';
  end if;
end $$;

\echo '--- RINGKASAN UJI KEAMANAN 0008 ---'
select test_id, hasil, detail from public._uji_security_results order by test_id;
select 'LOLOS: ' || count(*) filter (where hasil = 'LOLOS') || ' | GAGAL: ' || count(*) filter (where hasil = 'GAGAL')
  || ' | TOTAL: ' || count(*) from public._uji_security_results;
select case when count(*) filter (where hasil = 'GAGAL') = 0
  then 'SEMUA UJI KEAMANAN 0008: LOLOS'
  else 'ADA UJI GAGAL — LIHAT BARIS GAGAL DI ATAS' end
  from public._uji_security_results;
