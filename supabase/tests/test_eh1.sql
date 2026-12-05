-- ============================================================================
-- SEWAAN — Uji E-H1 (FASE 1, 6 Des 2026): setting
--   require_paid_before_completed + guard completed di transition_booking.
--
-- FILE BARU — koordinator yang menggabungkan ke suite (JANGAN edit file
--   tes yang ada). Dijalankan SETELAH test_functional.sql (butuh fixture
--   di sana: users 11111111 customer / 22222222 mitra terverifikasi,
--   service slug 'bersih-rumah-uji') dan SETELAH fragmen
--   /tmp/phase1/e-h1-setting.sql ditempel koordinator ke 0008.
--
--   * S-EH1-1 LOLOS juga SEBELUM fragmen diterapkan (mendokumentasikan
--     perilaku saat ini: completed tanpa paid tetap lolos).
--   * S-EH1-2 s.d. S-EH1-6 membutuhkan fragmen: SEBELUM fragmen mereka
--     GAGAL (completed tidak ditolak / tidak ada pesan yang diharapkan)
--     — dan justru itulah bukti bahwa guard-lah yang menegakkannya.
--
-- PENCATATAN (pola sama seperti test_security_0008.sql): setiap uji
--   mencatat ID + LOLOS/GAGAL + detail ke public._uji_eh1_results.
--   Penolakan diatribusikan ke PESAN SPESIFIK (sqlerrm LIKE
--   '%COMPLETED_REQUIRES_PAID_PAYMENT%' / '%... tidak valid%'), BUKAN
--   "error apa pun -> LOLOS": ditolak oleh error lain = GAGAL.
--   Gerbang di akhir file me-raise exception bila ada satu pun GAGAL.
--   Setting dikembalikan ke 'false' di akhir agar file uji berikutnya
--   mulai dari perilaku default.
-- ============================================================================

drop table if exists public._uji_eh1_results;
create table public._uji_eh1_results (
  test_id text primary key,
  hasil text not null check (hasil in ('LOLOS', 'GAGAL')),
  detail text
);
grant select, insert, update, delete on public._uji_eh1_results
  to anon, authenticated, service_role;

-- Identitas mitra (GUC stub, pola sama seperti test_functional UJI 2).
select set_config('sewaan.test_uid', '22222222-2222-2222-2222-222222222222', false);
select set_config('request.jwt.claims', '{"role":"authenticated"}', false);

-- ---------- Fixture: 6 booking uji (B1..B6), mitra 2222, pelanggan 1111 ----------
insert into public.bookings
  (id, customer_id, partner_id, partner_service_id, address_snapshot, scheduled_at,
   service_price, service_fee, total_price, commission_amount, partner_amount, payment_method)
select v.id, '11111111-1111-1111-1111-111111111111', pp.id, ps.id,
  'Jl. Contoh No. 1, Neglasari, Tangerang', now() + interval '2 hours',
  100000, 0, 100000, 0, 100000, v.pm::public.payment_method
from (values
  ('e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b1'::uuid, 'cash'),
  ('e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b2'::uuid, 'cash'),
  ('e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b3'::uuid, 'bank_transfer'),
  ('e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b4'::uuid, 'qris'),
  ('e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b5'::uuid, 'cash'),
  ('e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b6'::uuid, 'cash')
) as v(id, pm)
join public.partner_profiles pp on pp.user_id = '22222222-2222-2222-2222-222222222222'
join public.partner_services ps on ps.partner_id = pp.id
where ps.service_id = (select id from public.services where slug = 'bersih-rumah-uji')
on conflict (id) do nothing;

-- ---------- Fixture payment ----------
-- B3: SATU payment 'paid' (transfer manual terkonfirmasi).
-- B4: HANYA payment 'unpaid' (QRIS, belum bayar).
-- B5: HANYA payment 'unpaid' TUNAI (method cash, gateway null).
-- B1/B2/B6: TIDAK ADA payment sama sekali.
insert into public.payments
  (id, booking_id, method, status, amount, gateway, gateway_ref, idempotency_key, paid_at)
values
  ('e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1c3', 'e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b3', 'bank_transfer', 'paid', 100000, 'manual', null, 'eh1-pay-3', now()),
  ('e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1c4', 'e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b4', 'qris', 'unpaid', 100000, 'xendit', 'inv-eh1-4', 'eh1-pay-4', null),
  ('e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1c5', 'e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b5', 'cash', 'unpaid', 100000, null, null, 'eh1-pay-5', null)
on conflict (id) do nothing;

-- Helper kecil: bawa satu booking dari pending ke in_progress (mitra 2222).
-- Dipakai di awal setiap blok uji; gagal di sini = setup gagal, bukan
-- guard yang diuji — blok uji mencatat GAGAL dengan detail setup.
create or replace function public._eh1_drive_to_in_progress(p_id uuid) returns void
  language plpgsql as $$
  begin
    perform public.transition_booking(p_id, 'accepted',
      '22222222-2222-2222-2222-222222222222', null);
    perform public.transition_booking(p_id, 'on_the_way',
      '22222222-2222-2222-2222-222222222222', null);
    perform public.transition_booking(p_id, 'in_progress',
      '22222222-2222-2222-2222-222222222222', null);
  end;
  $$;

-- Helper kecil: set nilai setting (idempotent; membuat baris bila belum ada).
create or replace function public._eh1_set_setting(p_value text) returns void
  language sql as $$
    insert into public.platform_settings (key, value, description)
    values ('require_paid_before_completed', p_value, 'E-H1 test')
    on conflict (key) do update set value = excluded.value;
  $$;

\echo '--- S-EH1-1: setting false (default) -> completed tanpa paid TETAP LOLOS ---'
do $$
declare
  v_id uuid := 'e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b1';
begin
  perform public._eh1_set_setting('false');
  perform public._eh1_drive_to_in_progress(v_id);
  begin
    perform public.transition_booking(v_id, 'completed',
      '22222222-2222-2222-2222-222222222222', 'Pekerjaan selesai');
  exception when others then
    insert into public._uji_eh1_results values ('S-EH1-1', 'GAGAL',
      'S-EH1-1 setting false: completed tanpa paid DITOLAK (seharusnya lolos): ' || left(sqlerrm, 120))
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'S-EH1-1: GAGAL (ditolak: %)', sqlerrm;
    return;
  end;
  if (select status from public.bookings where id = v_id) = 'completed'
     and exists (select 1 from public.commissions where booking_id = v_id) then
    insert into public._uji_eh1_results values ('S-EH1-1', 'LOLOS',
      'S-EH1-1 setting false: completed tanpa paid LOLOS + komisi terbentuk (perilaku saat ini)')
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'S-EH1-1: LOLOS';
  else
    insert into public._uji_eh1_results values ('S-EH1-1', 'GAGAL',
      'S-EH1-1 setting false: status/komisi tidak sesuai setelah completed')
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'S-EH1-1: GAGAL (status/komisi tidak sesuai)';
  end if;
end $$;

\echo '--- S-EH1-2: setting true, tanpa payment -> completed DITOLAK (pesan spesifik) ---'
do $$
declare
  v_id uuid := 'e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b2';
begin
  perform public._eh1_set_setting('true');
  perform public._eh1_drive_to_in_progress(v_id);
  begin
    perform public.transition_booking(v_id, 'completed',
      '22222222-2222-2222-2222-222222222222', 'Pekerjaan selesai');
    insert into public._uji_eh1_results values ('S-EH1-2', 'GAGAL',
      'S-EH1-2 setting true tanpa payment: completed TIDAK DITOLAK (guard tidak jalan!)')
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'S-EH1-2: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%COMPLETED_REQUIRES_PAID_PAYMENT%'
       and (select status from public.bookings where id = v_id) = 'in_progress'
       and not exists (select 1 from public.commissions where booking_id = v_id) then
      insert into public._uji_eh1_results values ('S-EH1-2', 'LOLOS',
        'S-EH1-2 setting true tanpa payment: LOLOS (ditolak COMPLETED_REQUIRES_PAID_PAYMENT, status tetap in_progress, tanpa komisi): ' || left(sqlerrm, 120))
        on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
      raise notice 'S-EH1-2: LOLOS (ditolak: %)', sqlerrm;
    else
      insert into public._uji_eh1_results values ('S-EH1-2', 'GAGAL',
        'S-EH1-2 setting true tanpa payment: ditolak TAPI bukan oleh guard E-H1 (atau status/komisi berubah): ' || left(sqlerrm, 120))
        on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
      raise notice 'S-EH1-2: GAGAL (ditolak bukan oleh guard: %)', sqlerrm;
    end if;
  end;
end $$;

\echo '--- S-EH1-3: setting true + payment paid -> completed LOLOS ---'
do $$
declare
  v_id uuid := 'e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b3';
begin
  perform public._eh1_set_setting('true');
  perform public._eh1_drive_to_in_progress(v_id);
  begin
    perform public.transition_booking(v_id, 'completed',
      '22222222-2222-2222-2222-222222222222', 'Pekerjaan selesai');
  exception when others then
    insert into public._uji_eh1_results values ('S-EH1-3', 'GAGAL',
      'S-EH1-3 setting true + paid: completed DITOLAK (seharusnya lolos): ' || left(sqlerrm, 120))
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'S-EH1-3: GAGAL (ditolak: %)', sqlerrm;
    return;
  end;
  if (select status from public.bookings where id = v_id) = 'completed'
     and exists (select 1 from public.commissions where booking_id = v_id) then
    insert into public._uji_eh1_results values ('S-EH1-3', 'LOLOS',
      'S-EH1-3 setting true + paid: completed LOLOS + komisi terbentuk')
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'S-EH1-3: LOLOS';
  else
    insert into public._uji_eh1_results values ('S-EH1-3', 'GAGAL',
      'S-EH1-3 setting true + paid: status/komisi tidak sesuai setelah completed')
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'S-EH1-3: GAGAL (status/komisi tidak sesuai)';
  end if;
end $$;

\echo '--- S-EH1-4: setting true + payment hanya unpaid -> completed DITOLAK ---'
do $$
declare
  v_id uuid := 'e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b4';
begin
  perform public._eh1_set_setting('true');
  perform public._eh1_drive_to_in_progress(v_id);
  begin
    perform public.transition_booking(v_id, 'completed',
      '22222222-2222-2222-2222-222222222222', 'Pekerjaan selesai');
    insert into public._uji_eh1_results values ('S-EH1-4', 'GAGAL',
      'S-EH1-4 setting true + unpaid: completed TIDAK DITOLAK (guard tidak jalan!)')
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'S-EH1-4: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%COMPLETED_REQUIRES_PAID_PAYMENT%'
       and (select status from public.bookings where id = v_id) = 'in_progress'
       and not exists (select 1 from public.commissions where booking_id = v_id) then
      insert into public._uji_eh1_results values ('S-EH1-4', 'LOLOS',
        'S-EH1-4 setting true + unpaid: LOLOS (ditolak COMPLETED_REQUIRES_PAID_PAYMENT, status tetap in_progress, tanpa komisi): ' || left(sqlerrm, 120))
        on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
      raise notice 'S-EH1-4: LOLOS (ditolak: %)', sqlerrm;
    else
      insert into public._uji_eh1_results values ('S-EH1-4', 'GAGAL',
        'S-EH1-4 setting true + unpaid: ditolak TAPI bukan oleh guard E-H1 (atau status/komisi berubah): ' || left(sqlerrm, 120))
        on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
      raise notice 'S-EH1-4: GAGAL (ditolak bukan oleh guard: %)', sqlerrm;
    end if;
  end;
end $$;

\echo '--- S-EH1-5: setting true + booking TUNAI tanpa payment paid -> DITOLAK (konsekuensi tunai) ---'
do $$
declare
  v_id uuid := 'e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b5';
begin
  perform public._eh1_set_setting('true');
  perform public._eh1_drive_to_in_progress(v_id);
  begin
    perform public.transition_booking(v_id, 'completed',
      '22222222-2222-2222-2222-222222222222', 'Pekerjaan selesai');
    insert into public._uji_eh1_results values ('S-EH1-5', 'GAGAL',
      'S-EH1-5 setting true + tunai unpaid: completed TIDAK DITOLAK (guard tidak jalan!)')
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'S-EH1-5: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%COMPLETED_REQUIRES_PAID_PAYMENT%'
       and (select status from public.bookings where id = v_id) = 'in_progress'
       and not exists (select 1 from public.commissions where booking_id = v_id) then
      insert into public._uji_eh1_results values ('S-EH1-5', 'LOLOS',
        'S-EH1-5 setting true + tunai unpaid: LOLOS (ditolak COMPLETED_REQUIRES_PAID_PAYMENT — MENDOKUMENTASIKAN: booking tunai terblokir sampai ada jalur konfirmasi tunai): ' || left(sqlerrm, 120))
        on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
      raise notice 'S-EH1-5: LOLOS (ditolak: %)', sqlerrm;
    else
      insert into public._uji_eh1_results values ('S-EH1-5', 'GAGAL',
        'S-EH1-5 setting true + tunai unpaid: ditolak TAPI bukan oleh guard E-H1 (atau status/komisi berubah): ' || left(sqlerrm, 120))
        on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
      raise notice 'S-EH1-5: GAGAL (ditolak bukan oleh guard: %)', sqlerrm;
    end if;
  end;
end $$;

\echo '--- S-EH1-6: setting bernilai rusak -> RAISE fail-closed (bukan diam-diam false) ---'
do $$
declare
  v_id uuid := 'e1e1e1e1-e1e1-e1e1-e1e1-e1e1e1e1e1b6';
begin
  perform public._eh1_set_setting('maybe');
  perform public._eh1_drive_to_in_progress(v_id);
  begin
    perform public.transition_booking(v_id, 'completed',
      '22222222-2222-2222-2222-222222222222', 'Pekerjaan selesai');
    insert into public._uji_eh1_results values ('S-EH1-6', 'GAGAL',
      'S-EH1-6 setting rusak: completed TIDAK MENOLAK (nilai rusak diam-diam diperlakukan sebagai false/true!)')
      on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
    raise notice 'S-EH1-6: GAGAL (tidak ditolak!)';
  exception when others then
    if sqlerrm like '%require_paid_before_completed tidak valid%'
       and (select status from public.bookings where id = v_id) = 'in_progress' then
      insert into public._uji_eh1_results values ('S-EH1-6', 'LOLOS',
        'S-EH1-6 setting rusak: LOLOS (fail-closed, RAISE terlihat, status tetap in_progress): ' || left(sqlerrm, 120))
        on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
      raise notice 'S-EH1-6: LOLOS (ditolak: %)', sqlerrm;
    else
      insert into public._uji_eh1_results values ('S-EH1-6', 'GAGAL',
        'S-EH1-6 setting rusak: ditolak TAPI bukan oleh validasi helper (atau status berubah): ' || left(sqlerrm, 120))
        on conflict (test_id) do update set hasil = excluded.hasil, detail = excluded.detail;
      raise notice 'S-EH1-6: GAGAL (ditolak bukan oleh helper: %)', sqlerrm;
    end if;
  end;
end $$;

-- ---------- Bersih-bersih: kembalikan setting ke default + reset GUC ----------
-- (PERFORM hanya valid di dalam fungsi plpgsql; di level atas pakai SELECT.)
select public._eh1_set_setting('false');
drop function if exists public._eh1_drive_to_in_progress(uuid);
drop function if exists public._eh1_set_setting(text);
select set_config('sewaan.test_uid', '', false);
select set_config('request.jwt.claims', '', false);

-- Ringkasan + GERBANG (pola test_functional): gagalkan file bila ada GAGAL.
select test_id, hasil, detail from public._uji_eh1_results order by test_id;
select 'UJI E-H1 LOLOS: ' || count(*) from public._uji_eh1_results where hasil = 'LOLOS';
select 'UJI E-H1 GAGAL: ' || count(*) from public._uji_eh1_results where hasil = 'GAGAL';
do $$
begin
  if exists (select 1 from public._uji_eh1_results where hasil = 'GAGAL') then
    raise exception 'SEWAAN: ada uji E-H1 GAGAL (lihat public._uji_eh1_results) — suite DIHENTIKAN';
  end if;
end $$;
