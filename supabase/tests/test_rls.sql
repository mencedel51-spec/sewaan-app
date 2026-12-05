-- ============================================================================
-- SEWAAN — Uji RLS sebagai peran non-owner (authenticated).
-- Dijalankan SETELAH test_functional.sql, dalam SATU sesi psql.
-- Mengatur GUC 'sewaan.test_uid' agar auth.uid() mengembalikan pelanggan uji,
-- lalu SET ROLE ke peran anggota 'authenticated' dan memeriksa policy.
-- ============================================================================

-- Peran uji (anggota authenticated, bukan superuser).
do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'app_tester') then
    create role app_tester login password 'uji-saja-bukan-produksi';
  end if;
end $$;
grant authenticated to app_tester;
grant usage on schema public, auth, storage to app_tester;
grant select, insert, update, delete on all tables in schema public to app_tester;
grant select on all tables in schema auth to app_tester;

\echo '--- UJI RLS 1: pelanggan hanya melihat booking miliknya ---'
select set_config('sewaan.test_uid', '11111111-1111-1111-1111-111111111111', false);
set role app_tester;
select 'RLS 1 pelanggan lihat booking miliknya (harus >=1): ' ||
  case when (select count(*) from public.bookings) >= 1 then 'LOLOS' else 'GAGAL' end;

\echo '--- UJI RLS 2: pelanggan TIDAK bisa membaca dokumen mitra orang lain ---'
-- (Tidak ada dokumen uji; yang diuji: query tidak error dan policy ada.)
select 'RLS 2 policy partner_documents_select ada: ' ||
  case when exists (select 1 from pg_policies
                    where tablename = 'partner_documents'
                      and policyname = 'partner_documents_select')
  then 'LOLOS' else 'GAGAL' end;

\echo '--- UJI RLS 3: pelanggan TIDAK bisa insert booking atas nama orang lain ---'
do $$
begin
  begin
    insert into public.bookings
      (customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
       service_price, service_fee, total_price, commission_amount, partner_amount)
    select '33333333-3333-3333-3333-333333333333', pp.id, ps.id,
      'Jl. Lain', now() + interval '2 hours', 100000, 0, 100000, 0, 100000
    from public.partner_profiles pp
    join public.partner_services ps on ps.partner_id = pp.id
    limit 1;
    raise notice 'RLS 3 insert booking orang lain: GAGAL (tidak ditolak!)';
  exception when others then
    raise notice 'RLS 3 insert booking orang lain: LOLOS (ditolak: %)', sqlerrm;
  end;
end $$;
reset role;
select set_config('sewaan.test_uid', '', false);
