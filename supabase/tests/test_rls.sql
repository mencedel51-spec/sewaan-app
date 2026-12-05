-- ============================================================================
-- SEWAAN — Uji RLS sebagai peran non-owner (authenticated).
-- Dijalankan SETELAH test_functional.sql, dalam SATU sesi psql.
-- Mengatur GUC 'sewaan.test_uid' agar auth.uid() mengembalikan pelanggan uji,
-- lalu SET ROLE ke peran anggota 'authenticated' dan memeriksa policy.
-- ============================================================================

-- (G, P2 — 5 Des 2026): setiap uji mencatat ke tabel
-- public._uji_rls_results (pola sama seperti _uji_security_results).
-- Gerbang di AKHIR file me-raise exception bila ada GAGAL, sehingga
-- psql (ON_ERROR_STOP=1) keluar nonzero dan run_local_tests.sh
-- (gerbang 7b) menggagalkan suite.
drop table if exists public._uji_rls_results;
create table public._uji_rls_results (
  test_id text primary key,
  hasil text not null check (hasil in ('LOLOS', 'GAGAL')),
  detail text
);
grant select, insert, update, delete on public._uji_rls_results
  to anon, authenticated, service_role;

-- Peran uji (anggota authenticated, bukan superuser).
-- (P3a — 5 Des 2026): TANPA password literal. Role ini hanya dipakai
-- lewat SET ROLE dari sesi superuser postgres; tidak ada login yang
-- membutuhkannya. Sebelumnya file ini berisi password hardcode (dihapus
-- seluruhnya, termasuk nilainya — jangan kembalikan password literal
-- ke file ini).
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'app_tester') then
    create role app_tester nologin;
  end if;
end $$;
grant authenticated to app_tester;
grant usage on schema public, auth, storage to app_tester;
grant select, insert, update, delete on all tables in schema public to app_tester;
grant select on all tables in schema auth to app_tester;

-- Fixture RLS (sebagai postgres, sebelum SET ROLE): pelanggan kedua
-- (9999...) yang TIDAK punya booking, + satu dokumen mitra milik
-- mitra 2222... agar RLS 2 tidak vacuous.
insert into auth.users (id, email) values
  ('99999999-9999-9999-9999-999999999999', 'pelanggan-lain@contoh.id')
on conflict (id) do nothing;
insert into public.users (id, role, full_name, phone) values
  ('99999999-9999-9999-9999-999999999999', 'customer', 'Pelanggan Lain', '+6281234567999')
on conflict (id) do nothing;
insert into public.customer_profiles (user_id) values
  ('99999999-9999-9999-9999-999999999999')
on conflict (user_id) do nothing;
insert into public.partner_documents (partner_id, doc_type, storage_path, status)
select pp.id, 'ktp', 'partner_docs/' || pp.id::text || '/ktp.jpg', 'pending'
from public.partner_profiles pp
where pp.user_id = '22222222-2222-2222-2222-222222222222'
on conflict do nothing;

\echo '--- UJI RLS 1: pelanggan hanya melihat booking miliknya ---'
-- (P3c — 5 Des 2026): dulu hanya count(*) >= 1 (lemah — tidak membuktikan
-- isolasi). Kini asersi EKSAK: semua baris yang terlihat adalah miliknya
-- (v_other = 0) dan jumlahnya >= 1; plus pelanggan lain (9999...) yang
-- tidak punya booking harus melihat 0 baris.
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
set role app_tester;
do $$
declare v_total int; v_mine int; v_other int;
begin
  select count(*) into v_total from public.bookings;
  select count(*) into v_mine from public.bookings
   where customer_id = '11111111-1111-1111-1111-111111111111';
  select count(*) into v_other from public.bookings
   where customer_id <> '11111111-1111-1111-1111-111111111111';
  if v_total >= 1 and v_mine = v_total and v_other = 0 then
    insert into public._uji_rls_results values ('RLS 1', 'LOLOS',
      format('pelanggan 1111: total=%s milik=%s orang-lain=%s', v_total, v_mine, v_other))
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 1 isolasi booking pelanggan: LOLOS (total=%, milik=%, lain=%)', v_total, v_mine, v_other;
  else
    insert into public._uji_rls_results values ('RLS 1', 'GAGAL',
      format('pelanggan 1111: total=%s milik=%s orang-lain=%s (harap total>=1, lain=0)', v_total, v_mine, v_other))
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 1 isolasi booking pelanggan: GAGAL (total=%, milik=%, lain=%)', v_total, v_mine, v_other;
  end if;
end $$;
-- Pelanggan lain (9999..., tanpa booking) harus melihat 0 baris.
reset role;
select set_config('sewaan.test_uid', '99999999-9999-9999-9999-999999999999', false);
set role app_tester;
do $$
declare v_n int;
begin
  select count(*) into v_n from public.bookings;
  if v_n = 0 then
    insert into public._uji_rls_results values ('RLS 1b', 'LOLOS', 'pelanggan 9999 (tanpa booking): 0 baris')
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 1b pelanggan lain lihat 0 booking: LOLOS';
  else
    insert into public._uji_rls_results values ('RLS 1b', 'GAGAL', format('pelanggan 9999 melihat %s baris booking (harap 0)', v_n))
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 1b pelanggan lain lihat 0 booking: GAGAL (% baris)', v_n;
  end if;
end $$;
reset role;

\echo '--- UJI RLS 2: pelanggan TIDAK bisa membaca dokumen mitra orang lain ---'
-- (P3c — 5 Des 2026): dulu hanya memeriksa policy ADA (hampir vacuous,
-- tanpa fixture). Kini: fixture dokumen mitra 2222 ada; pelanggan 1111
-- (bukan pemilik, bukan admin) harus melihat 0 baris; pemilik mitra
-- (2222) harus melihat >= 1 baris — membuktikan fixture-nya nyata.
insert into public._uji_rls_results (test_id, hasil, detail)
select 'RLS 2', case when exists (select 1 from pg_policies
                    where tablename = 'partner_documents'
                      and policyname = 'partner_documents_select') then 'LOLOS' else 'GAGAL' end, 'RLS 2 policy partner_documents_select ada';
select test_id || ': ' || hasil as "RLS 2" from public._uji_rls_results where test_id = 'RLS 2';
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
set role app_tester;
do $$
declare v_n int;
begin
  select count(*) into v_n from public.partner_documents;
  if v_n = 0 then
    insert into public._uji_rls_results values ('RLS 2a', 'LOLOS', 'pelanggan 1111: 0 dokumen mitra terlihat')
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 2a pelanggan tidak baca dokumen mitra: LOLOS (0 baris)';
  else
    insert into public._uji_rls_results values ('RLS 2a', 'GAGAL', format('pelanggan 1111 melihat %s dokumen mitra (harap 0)', v_n))
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 2a pelanggan tidak baca dokumen mitra: GAGAL (% baris)', v_n;
  end if;
end $$;
-- Pemilik mitra (2222) HARUS melihat dokumennya sendiri (kontrol non-vacuous).
reset role;
select set_config('sewaan.test_uid', '22222222-2222-2222-2222-222222222222', false);
set role app_tester;
do $$
declare v_n int;
begin
  select count(*) into v_n from public.partner_documents;
  if v_n >= 1 then
    insert into public._uji_rls_results values ('RLS 2b', 'LOLOS', format('pemilik mitra 2222: %s dokumen terlihat', v_n))
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 2b pemilik mitra baca dokumen sendiri: LOLOS (% baris)', v_n;
  else
    insert into public._uji_rls_results values ('RLS 2b', 'GAGAL', 'pemilik mitra 2222: 0 dokumen (fixture hilang — uji tidak valid)')
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 2b pemilik mitra baca dokumen sendiri: GAGAL (0 baris — fixture hilang)';
  end if;
end $$;
reset role;
-- Kembalikan identitas pelanggan 1111 untuk RLS 3 di bawah.
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
set role app_tester;

\echo '--- UJI RLS 3: pelanggan TIDAK bisa insert booking atas nama orang lain ---'
-- CATATAN (0008/C1): pelanggan tidak lagi bisa membaca tabel dasar
-- partner_profiles, jadi id mitra diambil dari VIEW publik
-- partner_profiles_public (yang memang boleh dibaca pelanggan).
-- (D-H2 — 6 Des 2026): atribusi SPESIFIK, pola S1b test_security_0008.sql.
--   Policy bookings_insert (0002) mensyaratkan customer_id = auth.uid();
--   insert atas nama 3333... dengan auth.uid()=1111... HARUS ditolak RLS
--   dengan SQLSTATE 42501 + 'new row violates row-level security policy'
--   (dibuktikan probing langsung 6 Des 2026). Error lain -> GAGAL.
--   Dua mekanisme TIDAK berlaku di sini: tidak ada guard INSERT lain yang
--   bisa menolak lebih dulu (bookings_price_guard lolos — harga sesuai
--   partner_services), dan 0-baris tidak mungkin (prasyarat di atas
--   memastikan SELECT mengembalikan 1 baris).
do $$
begin
  -- Prasyarat: harus ada layanan mitra yang terlihat pelanggan; bila tidak
  -- ada, INSERT ... SELECT menghasilkan 0 baris tanpa error dan uji menjadi
  -- tidak valid (vacuous) — laporkan GAGAL agar tidak lolos diam-diam.
  if not exists (select 1 from public.partner_profiles_public v
                  join public.partner_services ps on ps.partner_id = v.id) then
    insert into public._uji_rls_results values ('RLS 3', 'GAGAL', 'RLS 3 insert booking orang lain: GAGAL (prasyarat: tidak ada layanan mitra terlihat — uji tidak valid)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'RLS 3 insert booking orang lain: GAGAL (prasyarat: tidak ada layanan mitra terlihat — uji tidak valid)';
    return;
  end if;
  begin
    insert into public.bookings
      (customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount)
    select '33333333-3333-3333-3333-333333333333', v.id, ps.id,
      'Jl. Lain', now() + interval '2 hours', 100000, 0, 100000, 0, 100000
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
    limit 1;
    insert into public._uji_rls_results values ('RLS 3', 'GAGAL', 'RLS 3 insert booking orang lain: GAGAL (tidak ditolak!)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'RLS 3 insert booking orang lain: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlstate = '42501' and sqlerrm like '%row-level security policy%' then
      insert into public._uji_rls_results values ('RLS 3', 'LOLOS', format('RLS 3 insert booking orang lain: LOLOS (ditolak RLS 42501: %s)', left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'RLS 3 insert booking orang lain: LOLOS (ditolak RLS 42501: %)', sqlerrm;
    else
      insert into public._uji_rls_results values ('RLS 3', 'GAGAL', format('RLS 3 insert booking orang lain: GAGAL (ditolak tapi bukan oleh policy bookings_insert, state=%s: %s)', sqlstate, left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
raise notice 'RLS 3 insert booking orang lain: GAGAL (ditolak bukan oleh policy bookings_insert, state=%: %)', sqlstate, sqlerrm;
    end if;
  end;
end $$;

-- ============================================================================
-- RLS 3-CTRL (D-H2 — 6 Des 2026): KONTROL POSITIF policy bookings_insert.
--   RLS 3 membuktikan policy MENOLAK insert atas nama orang lain; kontrol
--   ini membuktikan policy yang sama MENGIZINKAN insert atas nama sendiri
--   (customer_id = auth.uid() = 1111...) — bila policy menolak SEMUA
--   insert, kontrol ini GAGAL dan RLS 3 ketahuan vacuous. Booking yang
--   terbentuk DIHAPUS kembali sebagai postgres (bukan app_tester — klien
--   tidak punya policy DELETE bookings). Masih sebagai app_tester di sini.
-- ============================================================================
--   Booking yang terbentuk DIHAPUS kembali sebagai postgres (bukan app_tester
--   — klien tidak punya policy DELETE bookings), dikenali lewat
--   address_snapshot penanda yang unik untuk kontrol ini.
-- ============================================================================
do $$
declare
  v_new uuid;
begin
  if not exists (select 1 from public.partner_profiles_public v
                  join public.partner_services ps on ps.partner_id = v.id) then
    insert into public._uji_rls_results values ('RLS 3-CTRL', 'GAGAL', 'RLS 3-CTRL insert sendiri: GAGAL (prasyarat: tidak ada layanan mitra terlihat — uji tidak valid)') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 3-CTRL insert sendiri: GAGAL (prasyarat tidak ada layanan terlihat)';
    return;
  end if;
  begin
    insert into public.bookings
      (customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount)
    select '11111111-1111-1111-1111-111111111111', v.id, ps.id,
      'Jl. Sendiri (RLS 3-CTRL)', now() + interval '2 hours', 100000, 0, 100000, 0, 100000
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
    limit 1
    returning id into v_new;
    insert into public._uji_rls_results values ('RLS 3-CTRL', 'LOLOS', format('RLS 3-CTRL insert atas nama sendiri BERHASIL (id %s, dihapus kembali setelah uji)', v_new)) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 3-CTRL insert sendiri: LOLOS (id %)', v_new;
  exception when others then
    insert into public._uji_rls_results values ('RLS 3-CTRL', 'GAGAL', format('RLS 3-CTRL insert atas nama sendiri DITOLAK (state=%s: %s) — policy menolak semua, RLS 3 vacuous!', sqlstate, left(sqlerrm, 120))) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 3-CTRL insert sendiri: GAGAL (ditolak: %)', sqlerrm;
  end;
end $$;
reset role;
-- Hapus booking kontrol (sebagai postgres) agar tidak mengotori fixture;
-- bila penanda masih ada, turunkan RLS 3-CTRL jadi GAGAL (kebocoran).
delete from public.bookings where address_snapshot = 'Jl. Sendiri (RLS 3-CTRL)';
do $$
begin
  if exists (select 1 from public.bookings where address_snapshot = 'Jl. Sendiri (RLS 3-CTRL)') then
    update public._uji_rls_results set hasil = 'GAGAL',
      detail = 'RLS 3-CTRL booking kontrol GAGAL dihapus (penanda masih ada)'
      where test_id = 'RLS 3-CTRL';
    raise notice 'RLS 3-CTRL pembersihan: GAGAL (booking kontrol masih ada)';
  end if;
end $$;

-- ============================================================================
-- RLS 3-CTRL2 (D-H2 — 6 Des 2026): KONTROL NEGATIF policy bookings_insert.
--   "Dimatikan" di sini berarti DIGANTI SEMENTARA dengan policy permisif
--   WITH CHECK (true) — BUKAN di-drop begitu saja: tanpa policy INSERT
--   sama sekali, RLS default-deny dan SEMUA insert ditolak 42501, jadi
--   probe tidak bisa membedakan (ditemukan empiris 6 Des 2026: probe
--   pertama GAGAL karena DROP polos). Policy permisif di-drop lagi lalu
--   policy asli dibuat ulang VERBATIM dari 0008 §11 (versi yang berlaku
--   saat ini — BUKAN 0002:228-241; 0008 menulis ulang bookings_insert
--   lewat view partner_profiles_public) dan pemulihan DIVERIFIKASI
--   dengan re-probe (insert orang lain harus ditolak RLS 42501 lagi) +
--   policy harus ada di pg_policies. Booking liar dikenali lewat
--   address_snapshot penanda dan dihapus sebagai postgres. Keadaan antar
--   blok (yang berganti peran postgres/app_tester) disampaikan lewat GUC
--   sesi 'sewaan.rls3ctrl2_*' — temp table tidak dipakai karena tabel
--   temp milik postgres tidak bisa ditulis peran app_tester.
--   Bila sesi mati di tengah kontrol, policy permisif bisa tertinggal —
--   TETAPI database ini dibuat ulang tiap jalan harness
--   (run_local_tests.sh langkah 1) dan kegagalan apa pun di sini
--   menggagalkan file secara lantang (gate akhir), bukan diam-diam;
--   tidak ada efek ke Cloud.
--   JEBAKAN RETURNING (ditemukan empiris 6 Des 2026): probe/re-probe
--   TIDAK BOLEH memakai INSERT ... RETURNING — baris customer 3333
--   tidak lolos policy bookings_select untuk uid 1111, sehingga
--   RETURNING sendiri me-raise 42501 'new row violates row-level
--   security policy' meski WITH CHECK lolos. Karena itu keberhasilan
--   probe diverifikasi sebagai postgres lewat baris penanda.
-- ============================================================================
drop policy if exists bookings_insert on public.bookings;
create policy bookings_insert on public.bookings for insert with check (true);
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
set role app_tester;
do $$
begin
  begin
    -- TANPA RETURNING (lihat komentar jebakan di atas): baris customer
    -- 3333 tidak terlihat policy bookings_select untuk uid 1111, sehingga
    -- INSERT ... RETURNING sendiri me-raise 42501.
    insert into public.bookings
      (customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount)
    select '33333333-3333-3333-3333-333333333333', v.id, ps.id,
      'Jl. Lain (RLS 3-CTRL2)', now() + interval '2 hours', 100000, 0, 100000, 0, 100000
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
    limit 1;
    perform set_config('sewaan.rls3ctrl2_probe', 'attempted-ok', false);
    raise notice 'RLS 3-CTRL2 probe (policy dimatikan): insert orang lain tidak ditolak';
  exception when others then
    perform set_config('sewaan.rls3ctrl2_probe', format('fail:state=%s:%s', sqlstate, left(sqlerrm, 100)), false);
    raise notice 'RLS 3-CTRL2 probe: GAGAL (tetap ditolak: %)', sqlerrm;
  end;
end $$;
reset role;
-- Verifikasi sebagai postgres (app_tester tidak bisa MELIHAT baris
-- customer 3333 lewat bookings_select): 'attempted-ok' hanya sah bila
-- baris penanda benar-benar ada.
do $$
begin
  if current_setting('sewaan.rls3ctrl2_probe', true) = 'attempted-ok' then
    if exists (select 1 from public.bookings where address_snapshot = 'Jl. Lain (RLS 3-CTRL2)') then
      perform set_config('sewaan.rls3ctrl2_probe', 'ok', false);
      raise notice 'RLS 3-CTRL2 probe: baris penanda terkonfirmasi ada';
    else
      perform set_config('sewaan.rls3ctrl2_probe', 'fail:tidak ada baris (SELECT 0 baris?)', false);
      raise notice 'RLS 3-CTRL2 probe: GAGAL (tidak ada exception tapi tidak ada baris)';
    end if;
  end if;
end $$;
-- Hapus booking liar probe + buat ulang policy VERBATIM (0008 §11 —
-- versi yang berlaku; P1-C: SENGAJA tanpa klausa booking_code).
delete from public.bookings where address_snapshot = 'Jl. Lain (RLS 3-CTRL2)';
drop policy if exists bookings_insert on public.bookings;
create policy bookings_insert on public.bookings for insert
  with check (
    customer_id = auth.uid()
    and status = 'pending'
    -- Mitra harus terverifikasi + online. View sudah memfilter verified.
    and exists (select 1 from public.partner_profiles_public v
                where v.id = partner_id
                  and v.is_online)
    and exists (select 1 from public.partner_services ps
                where ps.id = partner_service_id
                  and ps.partner_id = partner_id
                  and ps.is_available and ps.deleted_at is null)
  );
-- Re-probe: insert orang lain harus ditolak RLS 42501 lagi (policy pulih).
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
set role app_tester;
do $$
begin
  begin
    -- TANPA RETURNING (alasan sama seperti probe di atas).
    insert into public.bookings
      (customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount)
    select '33333333-3333-3333-3333-333333333333', v.id, ps.id,
      'Jl. Lain (RLS 3-CTRL2 re-probe)', now() + interval '2 hours', 100000, 0, 100000, 0, 100000
    from public.partner_profiles_public v
    join public.partner_services ps on ps.partner_id = v.id
    limit 1;
    perform set_config('sewaan.rls3ctrl2_reprobe', 'leaked', false);
    raise notice 'RLS 3-CTRL2 re-probe: GAGAL (insert orang lain BERHASIL — policy tidak pulih!)';
  exception when others then
    if sqlstate = '42501' and sqlerrm like '%row-level security policy%' then
      perform set_config('sewaan.rls3ctrl2_reprobe', 'ok', false);
      raise notice 'RLS 3-CTRL2 re-probe: LOLOS (ditolak RLS lagi)';
    else
      perform set_config('sewaan.rls3ctrl2_reprobe', format('fail:state=%s:%s', sqlstate, left(sqlerrm, 100)), false);
      raise notice 'RLS 3-CTRL2 re-probe: GAGAL (error lain: %)', sqlerrm;
    end if;
  end;
end $$;
reset role;
-- Verifikasi kebocoran sebagai postgres: 'leaked' tanpa baris penanda
-- berarti SELECT 0 baris (bukan policy bocor) — turunkan jadi 'fail'.
do $$
begin
  if current_setting('sewaan.rls3ctrl2_reprobe', true) = 'leaked'
     and not exists (select 1 from public.bookings where address_snapshot = 'Jl. Lain (RLS 3-CTRL2 re-probe)') then
    perform set_config('sewaan.rls3ctrl2_reprobe', 'fail:tidak ada baris tapi tidak ada exception (SELECT 0 baris?)', false);
  end if;
end $$;
-- Bersihkan booking liar re-probe (bila ada) + putuskan hasil akhir.
delete from public.bookings where address_snapshot = 'Jl. Lain (RLS 3-CTRL2 re-probe)';
do $$
declare
  v_probe text := current_setting('sewaan.rls3ctrl2_probe', true);
  v_reprobe text := current_setting('sewaan.rls3ctrl2_reprobe', true);
  v_policy_ok boolean;
  v_clean_ok boolean;
begin
  select exists (select 1 from pg_policies where schemaname = 'public'
                  and tablename = 'bookings' and policyname = 'bookings_insert')
    into v_policy_ok;
  select not exists (select 1 from public.bookings
                      where address_snapshot in ('Jl. Lain (RLS 3-CTRL2)',
                                                 'Jl. Lain (RLS 3-CTRL2 re-probe)'))
    into v_clean_ok;
  if v_probe = 'ok' and v_reprobe = 'ok' and v_policy_ok and v_clean_ok then
    insert into public._uji_rls_results values ('RLS 3-CTRL2', 'LOLOS', 'RLS 3-CTRL2 policy dimatikan -> insert orang lain BERHASIL; policy dibuat ulang verbatim, re-probe ditolak RLS 42501, booking liar dihapus') on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 3-CTRL2: LOLOS (sensitif terhadap policy, pemulihan terverifikasi)';
  else
    insert into public._uji_rls_results values ('RLS 3-CTRL2', 'GAGAL', format('RLS 3-CTRL2 pemulihan tidak lengkap (probe=%s, re-probe=%s, policy ada=%s, bersih=%s)', v_probe, v_reprobe, v_policy_ok, v_clean_ok)) on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'RLS 3-CTRL2 pemulihan tidak lengkap: GAGAL (probe=%, re-probe=%, policy=%, bersih=%)', v_probe, v_reprobe, v_policy_ok, v_clean_ok;
  end if;
end $$;
reset role;
select set_config('sewaan.test_uid', '', false);

-- Ringkasan + GERBANG (G): gagalkan file ini bila ada satu pun GAGAL.
select test_id, hasil, detail from public._uji_rls_results order by test_id;
select 'UJI RLS LOLOS: ' || count(*) from public._uji_rls_results where hasil = 'LOLOS';
select 'UJI RLS GAGAL: ' || count(*) from public._uji_rls_results where hasil = 'GAGAL';
do $$
begin
  if exists (select 1 from public._uji_rls_results where hasil = 'GAGAL') then
    raise exception 'SEWAAN: ada uji RLS GAGAL (lihat public._uji_rls_results) — suite DIHENTIKAN';
  end if;
end $$;
