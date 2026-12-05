-- ============================================================================
-- SEWAAN — Migrasi 0008: Security Remediation (R-0, A1–A3, B1–B2, C1,
--   D1–D3, K11–K16)
-- Sumber: SECURITY REMEDIATION PLAN v2 + audit klarifikasi + audit penutup
--   K11–K15 (5 Des 2026). TIDAK ADA perubahan pada migrasi 0001–0007.
--
-- ATURAN EKSEKUSI (K15): file ini HARUS diterapkan dalam SATU transaksi
--   (mis. `supabase db push` atau `psql -1 -f 0008_...sql`). JANGAN jalankan
--   dengan autocommit per statement: flag internal transaction-scoped
--   (set_config ..., true) yang dipakai langkah normalisasi K15 hanya hidup
--   di dalam satu transaksi. JANGAN menyematkan BEGIN/COMMIT di file ini
--   (akan meng-commit transaksi luar lebih awal di bawah `db push`).
--
-- URUTAN DI DALAM FILE (K15 + dependensi):
--   1. R-0 helper ketat (is_admin/is_internal/is_service_role) — dipakai
--      semua guard/trigger di bawah, jadi harus paling dulu.
--   2. Guard pembayaran baru (D1/D3/K13) — harus terpasang SEBELUM
--      normalisasi K15, karena normalisasi melewati guard lewat flag.
--   3. set flag internal -> normalisasi proof '' -> NULL -> reset flag.
--   4. DO block duplicate-check (RAISE EXCEPTION bila duplikat).
--   5. CREATE UNIQUE INDEX payments_proof_path_unique.
--   6. Sisa perubahan (A1/A3, guard lain, B1/B2, C1, D2, D3-storage, A2).
--
-- KOREKSI TERHADAP PLAN v2 (didokumentasikan, bukan diam-diam):
--   K14 (audit penutup): A3 memakai `SET search_path = ''` (BUKAN 'public')
--      + kualifikasi skema penuh, karena 'public' masih membiarkan
--      pg_temp membayangi nama relasi di dalam fungsi SECURITY DEFINER.
--      Semua fungsi yang ditulis ulang di sini dipin '' + dikualifikasi,
--      termasuk trigger bertingkat yang mewarisi search_path definer.
--   K11 (audit penutup): pengecualian bootstrap memakai `session_user`
--      (BUKAN current_user), karena current_user berubah menjadi owner
--      selama eksekusi SECURITY DEFINER.
--   K12/K13: unique partial index + normalisasi '' -> NULL (awal guard).
--   K15: urutan + DO block + syarat satu transaksi (di atas).
--   DEV-C1 (tambahan dari implementasi, di luar plan v2 — WAJIB agar tidak
--      ada regresi): pengetatan policy partner_profiles_select (C1)
--      membuat subquery EXISTS ke partner_profiles di policy
--      partner_services_select dan bookings_insert gagal untuk pelanggan
--      (RLS tabel dasar kini hanya owner+admin). Kedua policy itu diubah
--      memakai view partner_profiles_public (hanya mitra terverifikasi,
--      kolom publik) sebagai pengganti — TIDAK melemahkan keamanan:
--      view hanya mengembalikan baris verified + kolom aman.
--   DEV-GEN (temuan pengujian 0008): generate_booking_code() dijadikan
--      SECURITY DEFINER — sebagai invoker, count(*) tunduk RLS pemanggil
--      sehingga kode bisa bertabrakan antar pelanggan (lihat §7).
--   REVISI P1 (5 Des 2026, lokal saja — 0008 belum pernah diterapkan di
--      Cloud): C (tolak booking_code eksplisit di trigger + loop retry
--      generator), D (trigger validasi harga booking), E (is_admin()
--      dihapus dari bypass guard pembayaran), F (reset flag internal di
--      akhir fungsi penyetel), P3-0008 (a–h: S-A3 7 definer, prefix
--      public. pada DDL fungsi, is_service_role plpgsql + EXCEPTION,
--      dokumen urutan trigger updated_at, DO block tanpa LIMIT, peringatan
--      moderasi view, uji grant generate_booking_code, rating mitra lama).
--   REVISI P1-K16 (5 Des 2026, lokal saja — 0008 belum pernah diterapkan
--      di Cloud): K-16 DITUTUP dengan desain assign_booking_code SECURITY
--      DEFINER (§7, §14): pemanggilan bersarang trigger -> generator
--      diperiksa haknya sebagai owner (postgres), sehingga grant EXECUTE
--      authenticated pada generate_booking_code DICABUT (hanya
--      service_role); INSERT booking sebagai authenticated tetap berhasil
--      lewat trigger definer (diuji S-GEN-grant penentu). S-A3 kini 7
--      definer (tambah assign_booking_code).
--      Satu temuan C: klausa `booking_code IS NULL` TIDAK bisa ditaruh di
--      WITH CHECK policy bookings_insert — RLS WITH CHECK dievaluasi
--      SETELAH BEFORE trigger, sehingga insert normal (kode sudah diisi
--      trigger) ikut ditolak; penolakan dilakukan di trigger
--      assign_booking_code (lihat §7). Dibuktikan empiris di DB lokal.
--   R-0 §2.3: setiap guard juga mengizinkan is_service_role() secara
--      eksplisit (penulis server sah: confirm-manual-payment,
--      xendit-webhook, request-refund, admin-set-role) — guard lama
--      memblokir mereka karena is_admin()/is_internal() NULL/false
--      untuk service role (temuan 0.1 v1).
--   REVISI FASE 1 (6 Des 2026, lokal saja — 0008 belum pernah diterapkan
--      di Cloud): C-H1 (§16: GRANT tabel least-privilege service_role +
--      celah anon/authenticated 0003+; langkah 3b harness tidak lagi
--      memberi grant blanket); A-H1 (§17: RPC transaksional
--      confirm_manual_payment — verifikasi + UPDATE paid + event + log +
--      notifikasi dalam SATU transaksi; handler hanya memanggil RPC ini);
--      E-H1 (§6 guard + §7 helper + §18 setting
--      require_paid_before_completed default false — completed
--      mensyaratkan paid HANYA bila setting true; request-payout hanya
--      menandai unpaid_commission_detected, tidak menolak); D-H1
--      (manifest test_inventory.txt + gerbang eksak); D-H2 (atribusi
--      SQLSTATE/pesan spesifik UJI 4a/4b/5/7b/7c + RLS 3 + kontrol).
--      S-A3 kini 9 definer (tambah confirm_manual_payment); S-A3-all
--      28 fungsi (tambah confirm_manual_payment +
--      require_paid_before_completed); S-A2 28 fungsi (tambah
--      verify_payment_proof + confirm_manual_payment +
--      require_paid_before_completed — D-M4 tertutup).
--      PENGECUALIAN P1-K16b (5 Des 2026): guard_bookings_update TIDAK
--      lagi mengizinkan is_service_role() — grep membuktikan tidak ada
--      Edge Function yang UPDATE bookings langsung (hanya SELECT;
--      penulis status hanya transition_booking via RPC + flag internal).
--      Lihat komentar di guard_bookings_update (§8).
--   D3: kebijakan storage 0004/0006 diselaraskan owner -> owner_id
--      (R-1: owner_id BELUM DIVERIFIKASI terisi di Cloud — gerbang
--      S-D3-cloud; bila tidak terisi, kembalikan ke owner + revisi plan).
--      storage.foldername() dipakai bila tersedia (to_regproc), cadangan
--      split_part (R-2: foldername BELUM DIVERIFIKASI di Cloud).
--   confirm-manual-payment: pemeriksaan ulang file saat konfirmasi adalah
--      perubahan Edge Function — TIDAK dilakukan di migrasi ini (tindak
--      lanjut terpisah, butuh pengujian sendiri). Lihat laporan akhir.
-- ============================================================================

-- ============================================================================
-- §1. R-0 — Helper identitas strict-boolean + is_service_role (JWT claims)
-- ============================================================================
-- is_service_role() membaca klaim 'role' dari request.jwt.claims (JWT yang
-- sudah divalidasi PostgREST). auth.role() TIDAK dipakai (deprecated di
-- Supabase baru). Klaim hilang/rusak/tak dikenal/bukan objek -> false
-- (fail closed, tanpa error — P3-(c)).

-- P3-(c): ditulis ulang sebagai plpgsql dengan blok EXCEPTION -> false.
-- Versi SQL sebelumnya memakai ::jsonb tanpa penanganan error: klaim JSON
-- rusak membuat query pemanggil ERROR (fail closed, tapi menggagalkan
-- seluruh pernyataan — termasuk jalur baca yang sah). Perilaku baru:
-- klaim rusak/tak dikenal/bukan objek JSON -> false (tetap fail closed,
-- tanpa error). Lihat S-R0f (diperbarui) + S-R0g.
create or replace function public.is_service_role() returns boolean
  language plpgsql stable as $$
  declare
    v_claims jsonb;
  begin
    begin
      v_claims := nullif(current_setting('request.jwt.claims', true), '')::jsonb;
    exception when others then
      return false;
    end;
    if v_claims is null then
      return false;
    end if;
    return coalesce(v_claims ->> 'role', '') = 'service_role';
  exception when others then
    return false;
  end;
  $$;
alter function public.is_service_role() set search_path = '';

create or replace function public.actor_id() returns uuid
  language sql stable as $$ select auth.uid(); $$;
alter function public.actor_id() set search_path = '';

create or replace function public.actor_role() returns public.user_role
  language sql stable security definer as $$
    select role from public.users where id = auth.uid();
  $$;
alter function public.actor_role() set search_path = '';

create or replace function public.is_admin() returns boolean
  language sql stable as $$ select coalesce(public.actor_role() = 'admin', false); $$;
alter function public.is_admin() set search_path = '';

create or replace function public.is_internal() returns boolean
  language sql stable as $$
    select coalesce(current_setting('sewaan.internal_update', true), '') = 'true';
  $$;
alter function public.is_internal() set search_path = '';

-- ============================================================================
-- §2. D1/D3/K13 — Guard pembayaran ditulis ulang sebagai allowlist
--   (K15 langkah 2: HARUS sebelum normalisasi §3.)
-- ============================================================================
create or replace function public.guard_payments_proof_update() returns trigger
  language plpgsql as $$
  declare
    v_uid text;
    v_first text;
    v_second text;
  begin
    -- K13: normalisasi '' -> NULL, BARIS PALING AWAL (sebelum allowlist).
    -- BEFORE UPDATE trigger boleh mengubah NEW. '' bukan NULL: dua baris
    -- '' akan bertabrakan pada unique index K12 bila tidak dinormalisasi.
    if new.proof_storage_path is not null and btrim(new.proof_storage_path) = '' then
      new.proof_storage_path := null;
    end if;
    -- P3-(d): kelola updated_at eksplisit di sini agar penyegaran
    -- stempel waktu tidak bergantung pada urutan eksekusi trigger
    -- alfabetis payments_proof_guard < payments_updated_at (keduanya
    -- BEFORE UPDATE pada payments; set_updated_at di 0001 tetap berjalan
    -- sesudahnya dan menimpa dengan now() yang sama — penugasan ganda ini
    -- tidak berbahaya). Tanpa ini, bila suatu saat urutan trigger berubah
    -- (mis. penamaan ulang), tidak ada yang menjamin updated_at tersegarkan
    -- pada update yang lolos guard. Diuji S9m.
    new.updated_at := now();
    -- Bypass server/internal (R-0 §2.3): service role + proses internal.
    -- Tanpa ini penulis server sah (confirm-manual-payment,
    -- xendit-webhook, request-refund) diblokir guard (temuan 0.1 v1).
    -- P1-E (5 Des 2026): is_admin() DIHAPUS dari bypass ini. Admin yang
    -- login dengan JWT authenticated sebelumnya lolos guard dan bisa
    -- mengubah status/amount payment miliknya sendiri langsung tanpa jejak
    -- (allowlist di bawah dilewati). Kini admin diperlakukan seperti
    -- pelanggan untuk UPDATE langsung: hanya proof_storage_path yang boleh
    -- berubah; konfirmasi/pengembalian dana wajib lewat Edge Function
    -- service-role (confirm-manual-payment, xendit-webhook,
    -- request-refund) atau prosedur flag §6.1 plan v2. Diuji S9-admin.
    if public.is_service_role() or public.is_internal() then
      return new;
    end if;
    -- D1 allowlist: pelanggan HANYA boleh mengubah proof_storage_path.
    -- (updated_at dikelola trigger set_updated_at, bukan kolom ini.)
    if new.id is distinct from old.id
       or new.booking_id is distinct from old.booking_id
       or new.method is distinct from old.method
       or new.status is distinct from old.status
       or new.amount is distinct from old.amount
       or new.currency is distinct from old.currency
       or new.gateway is distinct from old.gateway
       or new.gateway_ref is distinct from old.gateway_ref
       or new.idempotency_key is distinct from old.idempotency_key
       or new.paid_at is distinct from old.paid_at
       or new.expires_at is distinct from old.expires_at
       or new.confirmed_by is distinct from old.confirmed_by
       or new.created_at is distinct from old.created_at then
      raise exception 'SEWAAN: pelanggan hanya boleh mengubah bukti transfer';
    end if;
    if old.status not in ('unpaid', 'pending') then
      raise exception 'SEWAAN: bukti hanya bisa dilampirkan sebelum pembayaran dikonfirmasi';
    end if;
    -- D3: validasi bukti bila diisi/diubah.
    if new.proof_storage_path is distinct from old.proof_storage_path
       and new.proof_storage_path is not null then
      v_uid := auth.uid()::text;
      -- (a) tolak traversal apa pun.
      if new.proof_storage_path like '%..%' then
        raise exception 'SEWAAN: path bukti tidak valid';
      end if;
      -- (b) format wajib <uid>/<booking_id>.<ext> = tepat 2 segmen.
      if array_length(string_to_array(new.proof_storage_path, '/'), 1) <> 2 then
        raise exception 'SEWAAN: path bukti tidak valid';
      end if;
      v_first := split_part(new.proof_storage_path, '/', 1);
      v_second := split_part(new.proof_storage_path, '/', 2);
      -- (c) segmen pertama = UID pemanggil. storage.foldername() dipakai
      -- bila tersedia; cadangan split_part (R-2: foldername TERKONFIRMASI
      -- dari sumber Supabase, BELUM DIVERIFIKASI pada proyek ini).
      if to_regproc('storage.foldername(text)') is not null then
        v_first := (storage.foldername(new.proof_storage_path))[1];
      end if;
      if v_uid is null or v_first is distinct from v_uid then
        raise exception 'SEWAAN: path bukti tidak valid';
      end if;
      -- (d) segmen kedua = <booking_id>.<ext>, ext diizinkan saja.
      if v_second !~* ('^' || old.booking_id::text || '\.(jpg|jpeg|png|webp)$') then
        raise exception 'SEWAAN: path bukti tidak valid';
      end if;
      -- (e) file harus ada di bucket payment_proofs dan milik pemanggil
      -- (owner_id teks; kolom owner lama dianggap deprecated — K1).
      if not exists (select 1 from storage.objects
                      where bucket_id = 'payment_proofs'
                        and name = new.proof_storage_path
                        and owner_id = auth.uid()::text) then
        raise exception 'SEWAAN: file bukti tidak ditemukan atau bukan milik Anda';
      end if;
      -- (f) anti-pakai-ulang: satu file hanya untuk satu pembayaran.
      if exists (select 1 from public.payments p
                  where p.proof_storage_path = new.proof_storage_path
                    and p.id is distinct from old.id) then
        raise exception 'SEWAAN: file bukti sudah dipakai pembayaran lain';
      end if;
    end if;
    return new;
  end;
  $$;
alter function public.guard_payments_proof_update() set search_path = '';
-- Trigger payments_proof_guard (0006) sudah mereferensikan fungsi ini
-- berdasarkan nama; replace fungsi sudah cukup, trigger tidak dibuat ulang.

-- ============================================================================
-- §3. K15 langkah 3–5 — Normalisasi proof '' -> NULL lewat flag internal
--   Guard (baru, §2) menolak baris paid/expired/refunded, jadi normalisasi
--   HANYA bisa lewat flag transaction-scoped. Flag disetel di sini, dipakai
--   tepat oleh UPDATE ini, lalu direset eksplisit (mati di COMMIT juga).
--   Blast radius flag di file ini: tepat UPDATE di bawah (sisanya DDL).
-- ============================================================================
select set_config('sewaan.internal_update', 'true', true);
update public.payments set proof_storage_path = null
 where proof_storage_path is not null and btrim(proof_storage_path) = '';
select set_config('sewaan.internal_update', 'false', true);

-- ============================================================================
-- §4. K15 langkah 6 — Duplicate-check: batalkan migrasi bila ada duplikat
--   (setelah normalisasi, sebelum index — agar pesan gagalnya jelas,
--   bukan bare unique-violation). RAISE EXCEPTION membatalkan seluruh
--   transaksi migrasi: db push gagal, 0008 tidak ditandai applied.
-- ============================================================================
do $$
declare
  v_dup_count int;
  v_samples text;
begin
  -- P3-(e): hitung SEMUA kelompok duplikat tanpa LIMIT. Versi lama memakai
  -- LIMIT 5 di dalam subquery sehingga v_dup_count understate bila ada
  -- lebih dari 5 kelompok duplikat (pesan batal menyebut angka yang salah).
  -- Contoh maks 5 diambil terpisah agar pesan tetap ringkas.
  select count(*) into v_dup_count
    from (
      select proof_storage_path
        from public.payments
       where proof_storage_path is not null
       group by proof_storage_path
      having count(*) > 1
    ) d;
  if v_dup_count > 0 then
    select string_agg(path, ', ' order by path) into v_samples
      from (
        select proof_storage_path as path
          from public.payments
         where proof_storage_path is not null
         group by proof_storage_path
        having count(*) > 1
         order by proof_storage_path
         limit 5
      ) s;
    raise exception 'SEWAAN 0008 DIBATALKAN: % kelompok jalur bukti dipakai lebih dari satu pembayaran (contoh: %). Selesaikan manual — pilih pembayaran yang mempertahankan path, kosongkan path pada pembayaran lain dan minta unggah ulang — lalu jalankan ulang migrasi. Lihat plan v2 §8 D3.',
      v_dup_count, v_samples;
  end if;
end $$;

-- ============================================================================
-- §5. K15 langkah 7 + K12 — Unique partial index anti-pakai-ulang
--   Backstop bila trigger/guard dilewati: dua transaksi bersamaan yang
--   sama-sama lolos cek guard (READ COMMITTED) tetap bertabrakan di index.
-- ============================================================================
create unique index if not exists payments_proof_path_unique
  on public.payments (proof_storage_path)
  where proof_storage_path is not null;

-- ============================================================================
-- §6. A1 + A3 — transition_booking: identitas dari auth.uid() + kualifikasi
-- ============================================================================
create or replace function public.transition_booking(
  p_booking_id uuid,
  p_to_status public.booking_status,
  p_actor_id uuid,
  p_note text default null
) returns setof public.bookings
  language plpgsql security definer as $$
  declare
    b public.bookings;
    v_role public.user_role;
    v_partner_id uuid;
    v_rate numeric;
    v_commission int;
    v_is_owner_partner boolean := false;
  begin
    -- 0. Tandai proses internal agar guard trigger (0002) mengizinkan.
    perform set_config('sewaan.internal_update', 'true', true);

    -- 1. Kunci baris booking — cegah dua transisi bersamaan.
    select * into b from public.bookings where id = p_booking_id for update;
    if not found then
      raise exception 'SEWAAN: booking % tidak ditemukan', p_booking_id;
    end if;
    if b.deleted_at is not null then
      raise exception 'SEWAAN: booking sudah dihapus';
    end if;

    -- 2. Peran aktor.
    select role into v_role from public.users where id = p_actor_id;
    if v_role is null then
      raise exception 'SEWAAN: aktor % bukan pengguna terdaftar', p_actor_id;
    end if;
    -- 2b. A1: identitas authenticated HARUS dari auth.uid(), bukan hanya
    -- parameter p_actor_id (impersonasi). Service role (klaim JWT
    -- service_role, auth.uid() NULL) boleh melewati aktor apa pun —
    -- pemanggil server (Edge Function) yang identitasnya sudah diverifikasi
    -- dari JWT. Validasi gagal -> transaksi batal -> flag ikut hilang.
    if not public.is_service_role() and auth.uid() is distinct from p_actor_id then
      raise exception 'SEWAAN: p_actor_id harus sama dengan pengguna login';
    end if;
    select id into v_partner_id from public.partner_profiles where user_id = p_actor_id;
    v_is_owner_partner := (v_partner_id is not null and v_partner_id = b.partner_id);

    -- 3. Validasi transisi + kepemilikan (tabel §5.2 Phase 1).
    if b.status = 'pending' and p_to_status = 'accepted' then
      if not (v_role = 'partner' and v_is_owner_partner) then
        raise exception 'SEWAAN: hanya mitra pemilik order yang boleh menerima';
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
      if v_role = 'customer' and b.customer_id is distinct from p_actor_id then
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
      -- E-H1 (FASE 1, 6 Des 2026): completed mensyaratkan paid — HANYA
      --   bila setting require_paid_before_completed = 'true'.
      --   Setting false (default) -> lewati guard, perilaku lama.
      --   Setting true + tidak ada payment 'paid' -> tolak SEBELUM ada
      --   tulisan apa pun (transaksi batal total: status, history, dan
      --   komisi semuanya tidak terjadi).
      --   PERINGATAN TUNAI: dengan setting=true, booking tunai yang
      --   payment-nya masih 'unpaid' (selalu, hari ini) DITOLAK di sini.
      --   JANGAN aktifkan setting ini di produksi sebelum Riki memutuskan
      --   kebijakan konfirmasi tunai (draft non-aktif:
      --   supabase/functions/confirm-cash-payment/index.ts).
      if public.require_paid_before_completed() then
        if not exists (select 1 from public.payments
                        where booking_id = b.id and status = 'paid') then
          raise exception 'COMPLETED_REQUIRES_PAID_PAYMENT: booking % belum memiliki pembayaran berstatus paid; selesaikan pembayaran dulu atau nonaktifkan setting require_paid_before_completed', b.id;
        end if;
      end if;
    elsif b.status = 'completed' and p_to_status = 'disputed' then
      if not (v_role = 'customer' and b.customer_id = p_actor_id) then
        raise exception 'SEWAAN: hanya pelanggan pemilik order yang boleh membuka sengketa';
      end if;
      if b.completed_at is null
         or now() > b.completed_at + interval '72 hours' then
        raise exception 'SEWAAN: batas sengketa 3x24 jam setelah selesai sudah lewat';
      end if;
      if exists (select 1 from public.complaints where booking_id = b.id) then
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
    update public.bookings
       set status = p_to_status,
           completed_at = case when p_to_status = 'completed' and b.status <> 'disputed'
                               then now() else completed_at end,
           cancelled_by = case when p_to_status = 'cancelled' then p_actor_id else cancelled_by end,
           cancel_reason = case when p_to_status = 'cancelled' then p_note else cancel_reason end
     where id = b.id;

    insert into public.booking_status_history (booking_id, from_status, to_status, changed_by, note)
      values (b.id, b.status, p_to_status, p_actor_id, p_note);

    -- 5. Efek samping per transisi.
    if p_to_status = 'accepted' then
      perform public.notify_user(b.customer_id, b.id, 'Pesanan diterima',
        'Mitra sudah menerima pesanan ' || b.booking_code || '.', 'booking_update');
    elsif p_to_status = 'rejected' then
      perform public.notify_user(b.customer_id, b.id, 'Pesanan ditolak',
        'Mitra menolak pesanan ' || b.booking_code || ': ' || coalesce(p_note, '-'), 'booking_update');
      -- Pembayaran online yang belum lunas -> kedaluwarsa.
      update public.payments set status = 'expired' where booking_id = b.id
        and method <> 'cash' and status in ('unpaid', 'pending');
    elsif p_to_status = 'cancelled' then
      perform public.notify_user(b.customer_id, b.id, 'Pesanan dibatalkan',
        'Pesanan ' || b.booking_code || ' dibatalkan.', 'booking_update');
      perform public.notify_user(
        (select user_id from public.partner_profiles where id = b.partner_id),
        b.id, 'Pesanan dibatalkan',
        'Pesanan ' || b.booking_code || ' dibatalkan.', 'booking_update');
      if b.status = 'disputed' then
        -- Putusan admin: komisi yang sempat terbentuk dibatalkan.
        update public.commissions set payout_status = 'rejected' where booking_id = b.id;
      end if;
      -- Bila sudah bayar online: ajukan refund (dieksekusi Edge Function).
      if exists (select 1 from public.payments where booking_id = b.id
                  and method <> 'cash' and status = 'paid') then
        insert into public.payment_events (payment_id, event_type, gateway_status)
          select id, 'refund_requested', 'menunggu eksekusi gateway'
            from public.payments where booking_id = b.id
             and method <> 'cash' and status = 'paid';
      end if;
    elsif p_to_status = 'on_the_way' then
      perform public.notify_user(b.customer_id, b.id, 'Mitra sedang menuju lokasi',
        'Mitra sedang menuju alamat Anda untuk pesanan ' || b.booking_code || '.', 'booking_update');
    elsif p_to_status = 'in_progress' then
      perform public.notify_user(b.customer_id, b.id, 'Pekerjaan dimulai',
        'Mitra sudah mulai mengerjakan pesanan ' || b.booking_code || '.', 'booking_update');
    elsif p_to_status = 'completed' then
      if b.status <> 'disputed' then
        -- Selesai pertama kali: bentuk komisi (rate dari platform_settings).
        v_rate := public.get_commission_rate();
        v_commission := round(b.total_price * v_rate / 100)::int;
        insert into public.commissions
          (booking_id, partner_id, rate_percent, commission_amount, partner_amount)
          values (b.id, b.partner_id, v_rate, v_commission, b.total_price - v_commission)
          on conflict (booking_id) do nothing;
        -- P1-KOMISI (5 Des 2026, lihat COMMISSION-AUTHORITY-2026-12-05.md):
        -- sinkronkan snapshot bookings dengan baris commissions yang
        -- otoritatif untuk payout. Bila rate berubah antara INSERT booking
        -- (snapshot rate lama) dan completed (rate saat completed), kedua
        -- nilai akan berbeda tanpa UPDATE ini. UPDATE membaca kembali
        -- baris commissions (bukan menghitung ulang) agar sumbernya satu.
        -- UPDATE ini lolos guard_bookings_update karena flag internal
        -- masih true; counter tidak ikut naik (status tidak berubah di
        -- UPDATE ini, dan old.status sudah 'completed').
        update public.bookings bk
           set commission_amount = c.commission_amount,
               partner_amount = c.partner_amount
          from public.commissions c
         where c.booking_id = bk.id and bk.id = b.id;
        perform public.notify_user(b.customer_id, b.id, 'Pekerjaan selesai',
          'Pesanan ' || b.booking_code || ' selesai. Silakan beri penilaian.', 'booking_update');
      else
        perform public.notify_user(b.customer_id, b.id, 'Sengketa diputuskan',
          'Sengketa pesanan ' || b.booking_code || ' diputuskan: pesanan tetap selesai.', 'booking_update');
      end if;
    elsif p_to_status = 'disputed' then
      perform public.notify_user(
        (select user_id from public.partner_profiles where id = b.partner_id),
        b.id, 'Ada pengaduan',
        'Pelanggan membuka sengketa untuk pesanan ' || b.booking_code || '.', 'complaint');
    end if;

    -- P1-F: reset flag internal di akhir jalur sukses, SETELAH semua
    -- tulisan selesai (UPDATE booking + history + efek samping di atas
    -- sudah dieksekusi beserta trigger bertingkatnya —
    -- guard_bookings_update, bookings_counter_trigger,
    -- guard_payments_proof_update — yang masih butuh flag=true selama
    -- UPDATE berlangsung). Tanpa reset, flag transaction-scoped tetap true
    -- sampai COMMIT dan UPDATE berikutnya dalam transaksi yang sama akan
    -- lolos guard (diuji S-F2). Jalur gagal (exception) membatalkan
    -- transaksi sehingga flag ikut hilang; reset di sini hanya untuk
    -- jalur sukses.
    perform set_config('sewaan.internal_update', 'false', true);

    return query select * from public.bookings where id = b.id;
  end;
  $$;
alter function public.transition_booking(uuid, public.booking_status, uuid, text) set search_path = '';

-- ============================================================================
-- §7. A3 — Fungsi pendukung booking: kualifikasi + search_path = ''
-- ============================================================================
-- P1-KOMISI (5 Des 2026): validasi KETAT, fail-closed. Nilai valid hanya
--   integer 0-100. Key TIDAK ADA (tidak ada baris) -> 0, sesuai seed 0003
--   (commission_rate_percent='0', K-6: rate 0 menunggu keputusan Riki).
--   Key ADA tapi nilainya '' / non-angka / negatif / desimal / >100 ->
--   RAISE EXCEPTION (JANGAN diam-diam jadi 0: konfigurasi rusak harus
--   gagal terlihat, bukan membentuk komisi 0 yang salah). Pola yang sama
--   dipakai parsing service_fee_default di guard_bookings_price_insert
--   (§8b). Lihat COMMISSION-AUTHORITY-2026-12-05.md.
create or replace function public.get_commission_rate() returns numeric
  language plpgsql stable as $$
  declare
    v_raw text;
    v_rate int;
  begin
    select value into v_raw from public.platform_settings where key = 'commission_rate_percent';
    if v_raw is null then
      return 0;
    end if;
    if v_raw !~ '^[0-9]+$' then
      raise exception 'SEWAAN: commission_rate_percent tidak valid (%) — harus integer 0-100', v_raw;
    end if;
    v_rate := v_raw::int;
    if v_rate < 0 or v_rate > 100 then
      raise exception 'SEWAAN: commission_rate_percent di luar rentang 0-100 (%)', v_raw;
    end if;
    return v_rate;
  end;
  $$;
alter function public.get_commission_rate() set search_path = '';

-- E-H1 (FASE 1, 6 Des 2026): helper baca setting
--   require_paid_before_completed. Pola disalin dari get_commission_rate()
--   di atas: key tidak ada -> nilai default aman (false); nilai rusak ->
--   RAISE EXCEPTION (jangan diam-diam jadi false — konfigurasi rusak
--   harus gagal terlihat). GRANT-nya di §14, di samping
--   get_commission_rate (bukan inline, mengikuti pola §7/§14).
--   Fungsi ini INVOKER (bukan definer): dipanggil dari dalam
--   transition_booking (definer) ia berjalan sebagai owner postgres;
--   dipanggil langsung, ia tunduk RLS pemanggil atas platform_settings.
create or replace function public.require_paid_before_completed() returns boolean
  language plpgsql stable as $$
  declare
    v_raw text;
  begin
    select value into v_raw from public.platform_settings where key = 'require_paid_before_completed';
    if v_raw is null then
      return false;
    end if;
    if v_raw = 'true' then
      return true;
    end if;
    if v_raw = 'false' then
      return false;
    end if;
    raise exception 'SEWAAN: require_paid_before_completed tidak valid (%) — harus ''true'' atau ''false''', v_raw;
  end;
  $$;
alter function public.require_paid_before_completed() set search_path = '';

create or replace function public.generate_booking_code() returns text
  -- DEV-GEN (temuan pengujian 0008, di luar plan v2): fungsi ini SEMULA
  -- invoker (tanpa SECURITY DEFINER), sehingga count(*) booking hari ini
  -- tunduk RLS pemanggil: pelanggan hanya menghitung booking yang terlihat
  -- dirinya, lalu menghasilkan kode yang SUDAH dipakai pelanggan lain
  -- (duplicate key). Dijadikan SECURITY DEFINER agar hitungan global dan
  -- kode unik; fungsi hanya mengembalikan string kode berurutan (sudah
  -- terlihat di setiap booking) — tidak ada data bocor. Advisory lock
  -- tetap session-scoped dan tidak berubah.
  -- P1-C (5 Des 2026): loop retry sampai kode bebas. Advisory lock
  -- menyerikan generator antar-transaksi, tetapi count(*)+1 masih bisa
  -- bertabrakan bila ada celah nomor (mis. booking terhapus: count turun
  -- sementara kode tertinggi tetap ada) — kandidat lalu diperiksa
  -- keberadaannya dan seq dinaikkan sampai bebas, di dalam lock yang sama.
  -- Dipilih loop pemeriksaan-eksistensi, BUKAN tangkap unique_violation:
  -- pelanggaran unik baru muncul saat INSERT, di luar kendali fungsi ini
  -- (trigger pemanggil tidak dapat menangkap error INSERT); unique
  -- constraint booking_code tetap menjadi backstop terakhir. Dengan
  -- penolakan kode eksplisit di assign_booking_code (di bawah), loop ini
  -- adalah pertahanan berlapis. Diuji S-GEN2 (celah nomor).
  language plpgsql security definer as $$
  declare
    today text := to_char(now() at time zone 'Asia/Jakarta', 'YYYYMMDD');
    seq int;
    v_code text;
  begin
    perform pg_advisory_xact_lock(hashtext('sewaan-booking-' || today));
    select count(*) + 1 into seq
      from public.bookings
     where booking_code like 'SWN-' || today || '-%';
    loop
      v_code := 'SWN-' || today || '-' || lpad(seq::text, 4, '0');
      exit when not exists (select 1 from public.bookings where booking_code = v_code);
      seq := seq + 1;
    end loop;
    return v_code;
  end;
  $$;
alter function public.generate_booking_code() set search_path = '';

create or replace function public.assign_booking_code() returns trigger
  -- P1-K16 (5 Des 2026): SECURITY DEFINER — penutup K-16. Trigger ini
  -- berjalan sebagai invoker; pemanggilan bersarang ke
  -- generate_booking_code() diperiksa haknya sebagai PEMANGGIL, sehingga
  -- selama fungsi ini invoker, grant EXECUTE authenticated pada generator
  -- tidak dapat dicabut (dulu K-16 UNRESOLVED). Sebagai SECURITY DEFINER,
  -- pemanggilan bersarang diperiksa sebagai OWNER (postgres): grant
  -- authenticated pada generator DICABUT (§14, hanya service_role),
  -- sementara INSERT booking sebagai authenticated tetap berhasil lewat
  -- trigger ini (diuji S-GEN-grant penentu). Blast radius nol: body
  -- fungsi HANYA memanggil generator + menolak kode eksplisit.
  -- LARANGAN KERAS: fungsi ini TIDAK BOLEH diberi query/operasi tambahan
  -- apa pun (baca/tulis tabel lain, parameter baru, efek samping) tanpa
  -- audit keamanan — setiap baris tambahan berjalan sebagai owner
  -- postgres dan melewati RLS. Bila perlu logika baru, taruh di trigger
  -- invoker terpisah, BUKAN di sini.
  language plpgsql security definer as $$
  begin
    -- P1-C (5 Des 2026): kode booking HANYA dibuat server lewat
    -- generate_booking_code(). Kode eksplisit dari INSERT DITOLAK —
    -- sebelumnya pelanggan bisa INSERT booking_code SWN-<hari>-<N+2> dan
    -- melumpuhkan pembuatan booking seharian (generator count(*)+1 lalu
    -- bertabrakan). '' tetap diperlakukan sebagai "tidak diisi" (kode
    -- dibuatkan), seperti perilaku lama.
    -- Penolakan dilakukan DI TRIGGER, bukan di WITH CHECK policy
    -- bookings_insert: RLS WITH CHECK dievaluasi SETELAH BEFORE trigger,
    -- sehingga klausa `booking_code IS NULL` di policy akan menolak SEMUA
    -- insert normal (trigger sudah mengisi kode sebelum policy diperiksa)
    -- — dibuktikan empiris 5 Des 2026 di DB lokal: insert normal tanpa
    -- kode -> 0 baris + RLS violation. Trigger adalah satu-satunya lapisan
    -- yang melihat nilai pra-trigger. Tidak ada jalur sah yang mengisi
    -- kode eksplisit (tidak ada INSERT booking di Edge Function/aplikasi;
    -- createBooking() di booking_repository.dart masih TODO). Diuji S-C1x.
    if new.booking_code is not null and new.booking_code <> '' then
      raise exception 'SEWAAN: booking_code dibuat sistem, tidak boleh diisi sendiri';
    end if;
    new.booking_code := public.generate_booking_code();
    return new;
  end;
  $$;
alter function public.assign_booking_code() set search_path = '';

create or replace function public.notify_user(
  p_user_id uuid, p_booking_id uuid, p_title text, p_body text, p_type text
) returns void
  language sql as $$
    insert into public.notifications (user_id, booking_id, title, body, type)
    values (p_user_id, p_booking_id, p_title, p_body, p_type);
  $$;
alter function public.notify_user(uuid, uuid, text, text, text) set search_path = '';

create or replace function public.refresh_partner_rating(p_partner_id uuid) returns void
  language plpgsql security definer as $$
  begin
    perform set_config('sewaan.internal_update', 'true', true);
    update public.partner_profiles pp
       set rating_avg = coalesce((
             select round(avg(rating)::numeric, 2) from public.reviews
              where partner_id = p_partner_id and deleted_at is null), 0),
           rating_count = (
             select count(*) from public.reviews
              where partner_id = p_partner_id and deleted_at is null)
     where pp.id = p_partner_id;
    -- P1-F: reset flag di akhir jalur sukses, SETELAH UPDATE di atas
    -- selesai (guard guard_partner_profile_fields yang dicegat UPDATE itu
    -- sudah lewat). Tanpa reset, flag tetap true sampai COMMIT dan tulisan
    -- berikutnya dalam transaksi yang sama lolos guard (diuji S-F3).
    perform set_config('sewaan.internal_update', 'false', true);
  end;
  $$;
alter function public.refresh_partner_rating(uuid) set search_path = '';

create or replace function public.reviews_rating_trigger() returns trigger
  language plpgsql as $$
  begin
    -- P3-(h): bila UPDATE memindahkan review ke mitra lain, hitung ulang
    -- KEDUA mitra (lama + baru). Sebelumnya hanya mitra baru yang dihitung
    -- ulang sehingga rating mitra lama tetap menghitung review yang sudah
    -- pindah. Aman: refresh_partner_rating() SECURITY DEFINER hanya
    -- menghitung ulang agregat dari review nyata (tidak ada parameter nilai
    -- arbitrer — S-RPR4a); perubahan partner_id sendiri dibatasi policy
    -- reviews_update_own (hanya pemilik review atau admin). Diuji S-RPR5.
    if tg_op = 'DELETE' then
      perform public.refresh_partner_rating(old.partner_id);
      return old;
    elsif tg_op = 'UPDATE' and old.partner_id is distinct from new.partner_id then
      perform public.refresh_partner_rating(old.partner_id);
      perform public.refresh_partner_rating(new.partner_id);
      return new;
    else
      perform public.refresh_partner_rating(new.partner_id);
      return new;
    end if;
  end;
  $$;
alter function public.reviews_rating_trigger() set search_path = '';

create or replace function public.bookings_counter_trigger() returns trigger
  language plpgsql as $$
  begin
    -- P1-F: flag TIDAK di-reset di trigger ini (sengaja). Trigger ini
    -- bersarang di dalam UPDATE transition_booking()/auto_cancel:
    -- setelah trigger ini kembali, fungsi pemanggil masih melakukan
    -- tulisan yang butuh flag (mis. UPDATE payments pada jalur rejected di
    -- transition_booking). Reset hanya dilakukan fungsi pemanggil terluar
    -- di akhir jalur suksesnya; reset di sini akan membersihkan flag
    -- pemanggil sebelum waktunya.
    -- Masuk completed pertama kali (bukan dari disputed) -> +1.
    if new.status = 'completed'
       and old.status not in ('completed', 'disputed') then
      perform set_config('sewaan.internal_update', 'true', true);
      update public.partner_profiles set total_jobs = total_jobs + 1 where id = new.partner_id;
      update public.customer_profiles set total_bookings = total_bookings + 1
        where user_id = new.customer_id;
    -- completed -> disputed -> cancelled (putusan admin) -> -1 kembali.
    elsif new.status = 'cancelled' and old.status = 'disputed' then
      perform set_config('sewaan.internal_update', 'true', true);
      update public.partner_profiles set total_jobs = greatest(total_jobs - 1, 0)
        where id = new.partner_id;
      update public.customer_profiles set total_bookings = greatest(total_bookings - 1, 0)
        where user_id = new.customer_id;
    end if;
    return new;
  end;
  $$;
alter function public.bookings_counter_trigger() set search_path = '';

create or replace function public.auto_cancel_stale_pending() returns int
  language plpgsql security definer as $$
  declare
    r record;
    n int := 0;
    v_timeout int;
  begin
    perform set_config('sewaan.internal_update', 'true', true);
    select coalesce(nullif((select value from public.platform_settings
      where key = 'booking_response_timeout_minutes'), '')::int, 15)
      into v_timeout;
    for r in select id, customer_id, partner_id, booking_code
               from public.bookings
              where status = 'pending'
                and created_at < now() - make_interval(mins => v_timeout)
              order by created_at
              for update
    loop
      update public.bookings set status = 'cancelled',
        cancel_reason = 'otomatis: mitra tidak merespons dalam ' || v_timeout || ' menit'
        where id = r.id;
      insert into public.booking_status_history (booking_id, from_status, to_status, changed_by, note)
        values (r.id, 'pending', 'cancelled', null,
                'otomatis: mitra tidak merespons dalam ' || v_timeout || ' menit');
      update public.payments set status = 'expired' where booking_id = r.id
        and method <> 'cash' and status in ('unpaid', 'pending');
      perform public.notify_user(r.customer_id, r.id, 'Pesanan dibatalkan otomatis',
        'Mitra tidak merespons pesanan ' || r.booking_code || ' dalam ' || v_timeout || ' menit.', 'booking_update');
      n := n + 1;
    end loop;
    -- P1-F: reset flag di akhir jalur sukses, SETELAH loop selesai
    -- (semua UPDATE bookings/payments + INSERT history/notifikasi beserta
    -- trigger bertingkatnya sudah lewat). Tanpa reset, flag tetap true
    -- sampai COMMIT dan tulisan berikutnya dalam transaksi yang sama lolos
    -- guard.
    perform set_config('sewaan.internal_update', 'false', true);
    return n;
  end;
  $$;
alter function public.auto_cancel_stale_pending() set search_path = '';

-- check_tile_rate_limit (0007): pin search_path DIKOREKSI public -> ''
-- (K14) + kualifikasi tabel.
create or replace function public.check_tile_rate_limit(
  p_ip_hash text,
  p_scope text,
  p_limit integer
)
returns table (
  o_allowed boolean,
  o_count integer,
  o_retry_after integer
)
language plpgsql
as $$
declare
  v_window timestamptz := date_trunc('minute', now());
  v_count integer;
  v_retry integer := 0;
begin
  insert into public.tile_rate_limits (ip_hash, scope, window_start, request_count)
    values (p_ip_hash, p_scope, v_window, 1)
    on conflict (ip_hash, scope, window_start)
    do update set request_count = public.tile_rate_limits.request_count + 1
    returning public.tile_rate_limits.request_count into v_count;

  if v_count > p_limit then
    v_retry := 60 - extract(second from now())::integer;
    if v_retry < 1 then v_retry := 1; end if;
    return query select false, v_count, v_retry;
    return;
  end if;

  if random() < 0.02 then
    delete from public.tile_rate_limits
      where window_start < now() - interval '1 hour';
  end if;

  return query select true, v_count, 0;
  return;
end;
$$;
alter function public.check_tile_rate_limit(text, text, integer) set search_path = '';

-- ============================================================================
-- §8. A3 — Guard trigger lain: kualifikasi + bypass service_role + pin ''
--   (Guard-guard ini dapat fire di dalam transaksi fungsi SECURITY DEFINER
--   dan MEWARISI search_path=''-nya — nama tak terkualifikasi akan gagal
--   di-resolve bila tidak dikualifikasi di sini.)
-- ============================================================================
create or replace function public.set_updated_at() returns trigger
  language plpgsql as $$
  begin
    new.updated_at = now();
    return new;
  end;
  $$;
alter function public.set_updated_at() set search_path = '';

create or replace function public.guard_users_role_change() returns trigger
  language plpgsql security definer as $$
  begin
    if (new.role is distinct from old.role
        or new.is_active is distinct from old.is_active)
       and not public.is_admin() and not public.is_internal() and not public.is_service_role() then
      raise exception 'SEWAAN: hanya admin yang boleh mengubah role/status akun';
    end if;
    return new;
  end;
  $$;
alter function public.guard_users_role_change() set search_path = '';

create or replace function public.guard_customer_profile_counters() returns trigger
  language plpgsql as $$
  begin
    if new.total_bookings is distinct from old.total_bookings
       and not public.is_internal() and not public.is_service_role() then
      raise exception 'SEWAAN: total_bookings hanya dihitung sistem';
    end if;
    return new;
  end;
  $$;
alter function public.guard_customer_profile_counters() set search_path = '';

create or replace function public.guard_partner_profile_fields() returns trigger
  language plpgsql as $$
  begin
    if (new.verification_status is distinct from old.verification_status
        or new.verified_at is distinct from old.verified_at
        or new.verified_by is distinct from old.verified_by
        or new.rating_avg is distinct from old.rating_avg
        or new.rating_count is distinct from old.rating_count
        or new.total_jobs is distinct from old.total_jobs)
       and not public.is_admin() and not public.is_internal() and not public.is_service_role() then
      raise exception 'SEWAAN: status verifikasi/rating hanya diubah admin/sistem';
    end if;
    return new;
  end;
  $$;
alter function public.guard_partner_profile_fields() set search_path = '';

create or replace function public.guard_bookings_update() returns trigger
  language plpgsql as $$
  declare
    changed text[];
  begin
    -- P1-K16b (5 Des 2026): bypass is_service_role() DIHAPUS dari guard
    -- ini. Bukti grep semua Edge Function (supabase/functions/*/index.ts):
    -- TIDAK ADA satu pun yang UPDATE bookings langsung — confirm-manual-
    -- payment, create-payment, dan xendit-webhook hanya SELECT bookings;
    -- satu-satunya penulis status adalah transition_booking() lewat RPC
    -- SQL, yang memakai flag internal (is_internal(), dipertahankan di
    -- bawah). Service key TIDAK BOLEH mengubah booking di luar
    -- transition_booking(); bila kelak ada penulis server yang sah,
    -- penulis itu WAJIB lewat transition_booking/RPC, bukan UPDATE
    -- langsung — atau bypass ini dibuka kembali HANYA untuk kolom yang
    -- dibutuhkannya, dengan alasan tertulis. Guard lain (payments, users,
    -- dsb.) TIDAK diubah: penulis service-role mereka sah dan diuji
    -- S10/S11/S12.
    if public.is_internal() then return new; end if;
    select array_agg(k) into changed from (
      select 'status' k where new.status is distinct from old.status
      union all select 'customer_id' where new.customer_id is distinct from old.customer_id
      union all select 'partner_id' where new.partner_id is distinct from old.partner_id
      union all select 'partner_service_id' where new.partner_service_id is distinct from old.partner_service_id
      union all select 'booking_code' where new.booking_code is distinct from old.booking_code
      union all select 'service_price' where new.service_price is distinct from old.service_price
      union all select 'service_fee' where new.service_fee is distinct from old.service_fee
      union all select 'total_price' where new.total_price is distinct from old.total_price
      union all select 'commission_amount' where new.commission_amount is distinct from old.commission_amount
      union all select 'partner_amount' where new.partner_amount is distinct from old.partner_amount
      union all select 'payment_method' where new.payment_method is distinct from old.payment_method
      union all select 'scheduled_at' where new.scheduled_at is distinct from old.scheduled_at
      union all select 'address_snapshot' where new.address_snapshot is distinct from old.address_snapshot
      union all select 'cancel_reason' where new.cancel_reason is distinct from old.cancel_reason
      union all select 'cancelled_by' where new.cancelled_by is distinct from old.cancelled_by
      union all select 'completed_at' where new.completed_at is distinct from old.completed_at
      union all select 'deleted_at' where new.deleted_at is distinct from old.deleted_at
    ) s;
    if changed is not null and array_length(changed, 1) > 0 then
      raise exception 'SEWAAN: kolom booking % hanya diubah lewat transition_booking()', changed;
    end if;
    -- Yang tersisa hanya 'notes': hanya pelanggan pemilik yang boleh.
    -- IS DISTINCT FROM (NULL-safe): customer_id NULL tidak boleh lolos
    -- sebagai "pemilik" bila auth.uid() NULL.
    if new.customer_id is distinct from auth.uid() and not public.is_admin() then
      raise exception 'SEWAAN: hanya pelanggan pemilik yang boleh mengubah catatan';
    end if;
    return new;
  end;
  $$;
alter function public.guard_bookings_update() set search_path = '';

-- ============================================================================
-- §8b. P1-D — Trigger validasi harga booking (BEFORE INSERT)
--   Harga booking dibaca ulang dari server (partner_services.price +
--   platform_settings), BUKAN dipercaya dari nilai INSERT klien.
--   Dipilih MENOLAK (RAISE EXCEPTION), bukan koreksi diam-diam, agar klien
--   yang salah hitung gagal terlihat (fail loudly) dan tidak ada booking
--   yang tersimpan dengan harga yang tidak pernah ditampilkan ke pelanggan.
--     service_price     = partner_services.price (harga final per mitra)
--     service_fee       = platform_settings 'service_fee_default' (saat ini 0)
--     total_price       = service_price + service_fee (CHECK 0001 juga ada)
--     commission_amount = round(total_price * commission_rate / 100)
--     partner_amount    = total_price - commission_amount
--   Komisi dihitung ulang dari platform_settings lewat get_commission_rate()
--   agar konsisten dengan komisi yang dibentuk transition_booking() saat
--   completed (rate 0 saat ini sehingga commission_amount=0 pada semua
--   fixture). UPDATE harga tidak perlu trigger ini: guard_bookings_update
--   sudah melarang perubahan kolom harga lewat UPDATE langsung.
--   Urutan trigger BEFORE INSERT (alfabetis, PostgreSQL mengeksekusi
--   trigger baris dalam urutan nama): bookings_code_assign lebih dulu,
--   lalu bookings_price_guard; guard harga tidak bergantung pada
--   booking_code. Trigger membaca partner_services sebagai invoker:
--   pelanggan hanya melihat layanan yang memang terlihat olehnya (RLS),
--   layanan tak terlihat -> ditolak 'layanan tidak ditemukan'.
--   Catatan aplikasi: lib/data/repositories/booking_repository.dart
--   createBooking() masih TODO — belum ada jalur aplikasi yang memakai
--   INSERT ini; trigger ini mengamankan jalur SQL/RPC saat createBooking
--   nanti dihubungkan. Diuji S-D-price.
-- ============================================================================
create or replace function public.guard_bookings_price_insert() returns trigger
  language plpgsql as $$
  declare
    v_price int;
    v_fee int;
    v_rate numeric;
    v_commission int;
    v_fee_raw text;
  begin
    select price into v_price from public.partner_services where id = new.partner_service_id;
    if v_price is null then
      raise exception 'SEWAAN: layanan tidak ditemukan';
    end if;
    -- service_fee_default: parse KETAT, fail-closed (P1-KOMISI 5 Des 2026).
    -- Key TIDAK ADA (tidak ada baris) -> 0, sesuai seed 0003
    -- (service_fee_default='0'). Key ADA tapi nilainya '' / non-angka /
    -- negatif / desimal -> RAISE EXCEPTION (sebelumnya diam-diam jadi 0 —
    -- konfigurasi rusak harus gagal terlihat, bukan membentuk harga yang
    -- salah). Pola yang sama dengan get_commission_rate() (§7).
    select value into v_fee_raw from public.platform_settings where key = 'service_fee_default';
    if v_fee_raw is null then
      v_fee := 0;
    elsif v_fee_raw !~ '^[0-9]+$' then
      raise exception 'SEWAAN: service_fee_default tidak valid (%) — harus integer >= 0', v_fee_raw;
    else
      v_fee := v_fee_raw::int;
    end if;
    v_rate := public.get_commission_rate();
    v_commission := round((v_price + v_fee) * v_rate / 100)::int;
    if new.service_price is distinct from v_price
       or new.service_fee is distinct from v_fee
       or new.total_price is distinct from (v_price + v_fee)
       or new.commission_amount is distinct from v_commission
       or new.partner_amount is distinct from (v_price + v_fee - v_commission) then
      raise exception 'SEWAAN: harga booking tidak sesuai harga layanan (service_price=% service_fee=% total_price=% commission_amount=% partner_amount=%)',
        v_price, v_fee, v_price + v_fee, v_commission, v_price + v_fee - v_commission;
    end if;
    return new;
  end;
  $$;
alter function public.guard_bookings_price_insert() set search_path = '';
drop trigger if exists bookings_price_guard on public.bookings;
create trigger bookings_price_guard before insert on public.bookings
  for each row execute function public.guard_bookings_price_insert();
-- P1-D (hak tabel): platform_settings dibuat di 0003, SETELAH grant blanket
-- 0002:56 (grant on all tables hanya mencakup tabel yang sudah ada) —
-- peran anon/authenticated tidak punya hak SELECT tabel atas
-- platform_settings di harness lokal (di Cloud, hak bawaan Supabase sudah
-- mencakupnya). Tanpa grant ini trigger di atas gagal 'permission denied
-- for table platform_settings' saat dibaca sebagai invoker (juga
-- get_commission_rate() yang dibacanya). Policy platform_settings_select
-- using(true) sudah menyatakan tabel ini memang dapat dibaca semua peran —
-- grant ini hanya menyelaraskan hak tabel dengan policy yang ada.
grant select on public.platform_settings to anon, authenticated;

create or replace function public.guard_notifications_update() returns trigger
  language plpgsql as $$
  begin
    if public.is_admin() or public.is_internal() or public.is_service_role() then return new; end if;
    if new.title is distinct from old.title
       or new.body is distinct from old.body
       or new.type is distinct from old.type
       or new.user_id is distinct from old.user_id
       or new.booking_id is distinct from old.booking_id then
      raise exception 'SEWAAN: notifikasi hanya boleh ditandai dibaca';
    end if;
    return new;
  end;
  $$;
alter function public.guard_notifications_update() set search_path = '';

create or replace function public.guard_payout_account_verified() returns trigger
  language plpgsql as $$
  begin
    if new.is_verified is distinct from old.is_verified
       and not public.is_admin() and not public.is_internal() and not public.is_service_role() then
      raise exception 'SEWAAN: verifikasi rekening hanya oleh admin';
    end if;
    return new;
  end;
  $$;
alter function public.guard_payout_account_verified() set search_path = '';

-- ============================================================================
-- §9. B1 — Policy INSERT users ketat (hanya customer aktif, milik sendiri)
-- ============================================================================
drop policy if exists users_insert_own on public.users;
create policy users_insert_own on public.users for insert
  with check (id = auth.uid() and role = 'customer' and is_active = true);

-- ============================================================================
-- §10. B2 — Trigger BEFORE INSERT users (invoker-rights, BUKAN definer)
--   Pengecualian bootstrap memakai session_user (K11): session_user tidak
--   berubah selama eksekusi SECURITY DEFINER (berbeda dengan current_user
--   yang menjadi owner fungsi). PostgREST terhubung sebagai 'authenticator'
--   (session_user TIDAK PERNAH 'postgres' untuk request API) — pengecualian
--   ini tidak membuka jalur bagi authenticated/anon. Hanya akses DB
--   langsung (SQL editor/psql/migrasi sebagai postgres) yang lolos, dan
--   akses itu sudah berarti kendali penuh atas database.
--   Trigger ini hanya benar setelah R-0 (is_internal() NULL membuat
--   kondisi AND menjadi NULL dan trigger tidak pernah raise).
-- ============================================================================
create or replace function public.guard_users_insert() returns trigger
  language plpgsql as $$
  begin
    if (new.role is distinct from 'customer' or new.is_active is distinct from true)
       and not public.is_admin() and not public.is_internal() and not public.is_service_role()
       and session_user <> 'postgres' then
      raise exception 'SEWAAN: pendaftaran hanya boleh sebagai customer aktif';
    end if;
    return new;
  end;
  $$;
alter function public.guard_users_insert() set search_path = '';
drop trigger if exists users_insert_guard on public.users;
create trigger users_insert_guard before insert on public.users
  for each row execute function public.guard_users_insert();

-- ============================================================================
-- §11. C1 — View publik mitra + pengetatan tabel dasar (SATU transaksi)
--   View owner-context (security_invoker default false — SENGAJA tidak
--   diubah ke true; dengan true, anon/pengguna biasa mendapat nol baris
--   karena RLS tabel dasar berlaku). security_barrier = true sebagai
--   defense-in-depth. FORCE RLS harus tetap OFF untuk partner_profiles
--   (bila aktif, query view sebagai owner pun difilter RLS -> view rusak).
--   Warning linter Supabase atas view tanpa security_invoker diterima
--   dengan alasan ini (risiko sisa R-9).
-- ============================================================================
drop policy if exists partner_profiles_select on public.partner_profiles;
create policy partner_profiles_select on public.partner_profiles for select
  using (user_id = auth.uid() or public.is_admin());

create or replace view public.partner_profiles_public
  -- P3-(f) PERINGATAN MODERASI KONTEN: kolom bio adalah teks bebas dari
  -- mitra dan dapat berisi PII (nomor telepon, alamat, dsb.) — view ini
  -- menampilkannya apa adanya karena bio adalah bagian profil publik yang
  -- disengaja; bila bio kelak perlu disensor/dimoderasi, tambahkan proses
  -- moderasi SEBELUM baris masuk view (bukan di view). Trade-off
  -- koordinat: round(..., 2) ≈ ±1,1 km — cukup untuk menampilkan area
  -- umum, TIDAK cukup untuk navigasi/pengurutan jarak akurat; pengurutan
  -- "terdekat" harus memakai jarak server-side dari koordinat presisi
  -- (bukan lat_public/lng_public).
  with (security_barrier = true) as
select
  id, display_name, bio, verification_status, is_online,
  rating_avg, rating_count, total_jobs,
  round(base_lat, 2) as lat_public,
  round(base_lng, 2) as lng_public,
  created_at
from public.partner_profiles
where verification_status = 'verified';

grant select on public.partner_profiles_public to anon, authenticated, service_role;

-- DEV-C1 (lihat header): dua policy 0002 yang subquery-nya mengandalkan
-- baris mitra terverifikasi yang terlihat publik — dialihkan ke view agar
-- alur pelanggan tetap jalan setelah pengetatan di atas.
drop policy if exists partner_services_select on public.partner_services;
create policy partner_services_select on public.partner_services for select
  using (
    public.is_admin()
    or exists (select 1 from public.partner_profiles pp
               where pp.id = partner_services.partner_id
                 and pp.user_id = auth.uid())
    or (is_available and deleted_at is null
        and exists (select 1 from public.partner_profiles_public v
                    where v.id = partner_services.partner_id))
  );

drop policy if exists bookings_insert on public.bookings;
-- P1-C: policy ini SENGAJA tanpa klausa booking_code. Kode eksplisit
-- ditolak di trigger assign_booking_code (§7): RLS WITH CHECK dievaluasi
-- SETELAH BEFORE trigger, sehingga `booking_code IS NULL` di sini akan
-- menolak semua insert normal (kode sudah diisi trigger sebelum policy
-- diperiksa) — dibuktikan empiris 5 Des 2026 di DB lokal.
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

-- ============================================================================
-- §12. D2 — Policy bukti hanya untuk bank_transfer
-- ============================================================================
drop policy if exists payments_update_proof on public.payments;
create policy payments_update_proof on public.payments for update
  using (method = 'bank_transfer' and exists (select 1 from public.bookings b
                 where b.id = payments.booking_id
                   and b.customer_id = auth.uid()))
  with check (method = 'bank_transfer' and exists (select 1 from public.bookings b
                      where b.id = payments.booking_id
                        and b.customer_id = auth.uid()));

-- ============================================================================
-- §13. D3 — Penyelarasan kebijakan storage owner -> owner_id (K1)
--   Predikat sama, kolom diganti. R-1: owner_id BELUM DIVERIFIKASI terisi
--   pada upload di proyek Cloud — gerbang S-D3-cloud sebelum produksi.
-- ============================================================================
-- partner_docs (0004)
drop policy if exists "partner_docs_select" on storage.objects;
create policy "partner_docs_select" on storage.objects for select
  using (bucket_id = 'partner_docs'
    and (owner_id = auth.uid()::text or exists (
      select 1 from public.users where id = auth.uid() and role = 'admin')));
drop policy if exists "partner_docs_insert" on storage.objects;
create policy "partner_docs_insert" on storage.objects for insert
  with check (bucket_id = 'partner_docs' and owner_id = auth.uid()::text);
drop policy if exists "partner_docs_update" on storage.objects;
create policy "partner_docs_update" on storage.objects for update
  using (bucket_id = 'partner_docs'
    and (owner_id = auth.uid()::text or exists (
      select 1 from public.users where id = auth.uid() and role = 'admin')))
  with check (bucket_id = 'partner_docs'
    and (owner_id = auth.uid()::text or exists (
      select 1 from public.users where id = auth.uid() and role = 'admin')));
drop policy if exists "partner_docs_delete" on storage.objects;
create policy "partner_docs_delete" on storage.objects for delete
  using (bucket_id = 'partner_docs'
    and (owner_id = auth.uid()::text or exists (
      select 1 from public.users where id = auth.uid() and role = 'admin')));
-- avatars (0004)
drop policy if exists "avatars_insert" on storage.objects;
create policy "avatars_insert" on storage.objects for insert
  with check (bucket_id = 'avatars' and owner_id = auth.uid()::text);
drop policy if exists "avatars_update" on storage.objects;
create policy "avatars_update" on storage.objects for update
  using (bucket_id = 'avatars' and owner_id = auth.uid()::text)
  with check (bucket_id = 'avatars' and owner_id = auth.uid()::text);
drop policy if exists "avatars_delete" on storage.objects;
create policy "avatars_delete" on storage.objects for delete
  using (bucket_id = 'avatars' and owner_id = auth.uid()::text);
-- service_images (0004)
drop policy if exists "service_images_insert" on storage.objects;
create policy "service_images_insert" on storage.objects for insert
  with check (bucket_id = 'service_images' and owner_id = auth.uid()::text);
drop policy if exists "service_images_update" on storage.objects;
create policy "service_images_update" on storage.objects for update
  using (bucket_id = 'service_images' and owner_id = auth.uid()::text)
  with check (bucket_id = 'service_images' and owner_id = auth.uid()::text);
drop policy if exists "service_images_delete" on storage.objects;
create policy "service_images_delete" on storage.objects for delete
  using (bucket_id = 'service_images' and owner_id = auth.uid()::text);
-- payment_proofs (0006)
drop policy if exists "payment_proofs_select" on storage.objects;
create policy "payment_proofs_select" on storage.objects for select
  using (bucket_id = 'payment_proofs'
    and (owner_id = auth.uid()::text or exists (
      select 1 from public.users where id = auth.uid() and role = 'admin')));
drop policy if exists "payment_proofs_insert" on storage.objects;
create policy "payment_proofs_insert" on storage.objects for insert
  with check (bucket_id = 'payment_proofs' and owner_id = auth.uid()::text);
drop policy if exists "payment_proofs_delete" on storage.objects;
create policy "payment_proofs_delete" on storage.objects for delete
  using (bucket_id = 'payment_proofs'
    and (owner_id = auth.uid()::text or exists (
      select 1 from public.users where id = auth.uid() and role = 'admin')));

-- ============================================================================
-- §14. A2 — Matriks EXECUTE minimum (PLAN v2 §4.3)
--   REVOKE EXECUTE FROM PUBLIC untuk semua fungsi, lalu GRANT minimum.
--   Owner (postgres) selalu punya EXECUTE atas fungsinya sendiri (implisit).
--   Trigger function tetap diberi grant peran invoker yang tepat
--   (authenticated/service_role) sesuai matriks — bukan PUBLIC.
--   Fungsi yang tanpa grant (actor_id: tidak dipakai; notify_user: hanya
--   dipanggil dua fungsi SECURITY DEFINER) hanya bisa dieksekusi owner.
-- ============================================================================
-- set_updated_at: trigger UPDATE — authenticated + service_role
revoke execute on function public.set_updated_at() from public;
grant execute on function public.set_updated_at() to authenticated, service_role;
-- actor_id: TIDAK DIPAKAI di mana pun — tanpa grant
revoke execute on function public.actor_id() from public;
-- actor_role: helper policy — anon + authenticated + service_role
revoke execute on function public.actor_role() from public;
grant execute on function public.actor_role() to anon, authenticated, service_role;
-- is_admin: helper policy — anon + authenticated + service_role
revoke execute on function public.is_admin() from public;
grant execute on function public.is_admin() to anon, authenticated, service_role;
-- is_internal: helper guard — anon + authenticated + service_role
revoke execute on function public.is_internal() from public;
grant execute on function public.is_internal() to anon, authenticated, service_role;
-- is_service_role: helper guard — anon + authenticated + service_role
revoke execute on function public.is_service_role() from public;
grant execute on function public.is_service_role() to anon, authenticated, service_role;
-- guard_users_role_change: trigger UPDATE users — authenticated + service_role
revoke execute on function public.guard_users_role_change() from public;
grant execute on function public.guard_users_role_change() to authenticated, service_role;
-- guard_users_insert: trigger INSERT users — authenticated + service_role
revoke execute on function public.guard_users_insert() from public;
grant execute on function public.guard_users_insert() to authenticated, service_role;
-- guard_customer_profile_counters: trigger UPDATE — authenticated + service_role
revoke execute on function public.guard_customer_profile_counters() from public;
grant execute on function public.guard_customer_profile_counters() to authenticated, service_role;
-- guard_partner_profile_fields: trigger UPDATE — authenticated + service_role
revoke execute on function public.guard_partner_profile_fields() from public;
grant execute on function public.guard_partner_profile_fields() to authenticated, service_role;
-- guard_bookings_update: trigger UPDATE — authenticated + service_role
revoke execute on function public.guard_bookings_update() from public;
grant execute on function public.guard_bookings_update() to authenticated, service_role;
-- guard_bookings_price_insert (P1-D): trigger INSERT bookings — authenticated + service_role
revoke execute on function public.guard_bookings_price_insert() from public;
grant execute on function public.guard_bookings_price_insert() to authenticated, service_role;
-- guard_notifications_update: trigger UPDATE — authenticated + service_role
revoke execute on function public.guard_notifications_update() from public;
grant execute on function public.guard_notifications_update() to authenticated, service_role;
-- guard_payout_account_verified: trigger UPDATE — authenticated + service_role
revoke execute on function public.guard_payout_account_verified() from public;
grant execute on function public.guard_payout_account_verified() to authenticated, service_role;
-- guard_payments_proof_update: trigger UPDATE — authenticated + service_role
revoke execute on function public.guard_payments_proof_update() from public;
grant execute on function public.guard_payments_proof_update() to authenticated, service_role;
-- get_commission_rate: dipanggil transition_booking — authenticated + service_role
revoke execute on function public.get_commission_rate() from public;
grant execute on function public.get_commission_rate() to authenticated, service_role;
-- require_paid_before_completed: helper E-H1 (FASE 1) — authenticated + service_role
revoke execute on function public.require_paid_before_completed() from public;
grant execute on function public.require_paid_before_completed() to authenticated, service_role;
-- generate_booking_code: HANYA dipanggil trigger assign_booking_code
--   (SECURITY DEFINER, P1-K16 5 Des 2026 — K-16 DITUTUP).
--   SECURITY DEFINER (DEV-GEN): hitungan kode harus global, bukan per-RLS pemanggil.
--   P1-K16: grant EXECUTE authenticated DICABUT — pemanggilan bersarang
--   dari trigger definer diperiksa haknya sebagai owner (postgres),
--   sehingga INSERT booking sebagai authenticated tetap berhasil TANPA
--   grant ini (tes penentu S-GEN-grant). RPC LANGSUNG sebagai
--   authenticated/anon HARUS permission denied (diuji S-GEN-rpc-auth/
--   S-GEN-rpc-anon); service_role dipertahankan karena generator juga
--   dapat dipanggil dari jalur server. REVOKE dari authenticated WAJIB
--   eksplisit: migrasi 0003 memberi grant langsung ke authenticated, dan
--   REVOKE FROM PUBLIC tidak mencabut grant peran itu (tanpa baris ini,
--   S-GEN-rpc-auth GAGAL — RPC langsung tetap lolos). Desain lama (P3-g:
--   grant authenticated dipertahankan karena trigger invoker) SUDAH TIDAK
--   BERLAKU — jangan kembalikan grant authenticated tanpa audit.
revoke execute on function public.generate_booking_code() from public;
revoke execute on function public.generate_booking_code() from authenticated;
grant execute on function public.generate_booking_code() to service_role;
-- assign_booking_code: trigger INSERT bookings — authenticated + service_role
--   (P1-K16: fungsi ini SECURITY DEFINER; grant trigger tetap diperlukan
--   karena trigger fire sebagai invoker — grant EXECUTE atas fungsi
--   trigger diperiksa terhadap peran yang memicu INSERT.)
revoke execute on function public.assign_booking_code() from public;
grant execute on function public.assign_booking_code() to authenticated, service_role;
-- notify_user: HANYA dipanggil transition_booking + auto_cancel (keduanya
-- SECURITY DEFINER) — tanpa grant; owner selalu bisa.
revoke execute on function public.notify_user(uuid, uuid, text, text, text) from public;
-- refresh_partner_rating: trigger reviews (invoker) + RPC — authenticated + service_role
--   (S-RPR: RPC langsung hanya menghitung ulang agregat dari review nyata;
--   tidak ada parameter nilai arbitrer, jadi tidak dapat memalsukan rating.)
revoke execute on function public.refresh_partner_rating(uuid) from public;
grant execute on function public.refresh_partner_rating(uuid) to authenticated, service_role;
-- reviews_rating_trigger: trigger reviews — authenticated + service_role
revoke execute on function public.reviews_rating_trigger() from public;
grant execute on function public.reviews_rating_trigger() to authenticated, service_role;
-- bookings_counter_trigger: trigger UPDATE status — authenticated + service_role
revoke execute on function public.bookings_counter_trigger() from public;
grant execute on function public.bookings_counter_trigger() to authenticated, service_role;
-- transition_booking: RPC + Edge Function — authenticated + service_role (+ A1)
revoke execute on function public.transition_booking(uuid, public.booking_status, uuid, text) from public;
grant execute on function public.transition_booking(uuid, public.booking_status, uuid, text) to authenticated, service_role;
-- auto_cancel_stale_pending: HANYA service role (+ owner via pg_cron)
revoke execute on function public.auto_cancel_stale_pending() from public;
grant execute on function public.auto_cancel_stale_pending() to service_role;
-- check_tile_rate_limit: HANYA service role (sudah benar di 0007)
revoke execute on function public.check_tile_rate_limit(text, text, integer) from public;
grant execute on function public.check_tile_rate_limit(text, text, integer) to service_role;
-- confirm_manual_payment: RPC transaksional A-H1 (FASE 1) — HANYA service_role.
--   CATATAN: REVOKE/GRANT-nya TIDAK di sini, melainkan inline tepat setelah
--   definisi fungsi di §17 (mengikuti pola verify_payment_proof §15).
--   Alasan: fungsi ini baru DIDEFINISIKAN di §17 (setelah §14); REVOKE
--   atas fungsi yang belum ada akan ERROR dan menggagalkan migrasi.
--   S-A2 tetap memeriksa grant-nya lewat has_function_privilege.

-- ============================================================================
-- §15. RPC verify_payment_proof — verifikasi bukti transfer manual (P0, 5 Des 2026)
--   MASALAH (temuan HIGH audit independen): confirm-manual-payment memeriksa
--   storage.objects lewat PostgREST (svc.schema("storage")), tetapi
--   config.toml hanya mengekspos ["public", "graphql_public"] — di Cloud
--   panggilan itu 500 dan konfirmasi manual mati total.
--   SOLUSI: RPC ini (SECURITY DEFINER, milik postgres) membaca
--   storage.objects LANGSUNG di Postgres; Edge Function hanya memanggil
--   RPC lewat PostgREST skema public. Skema storage TETAP TIDAK diekspos
--   di config.toml (jangan tambahkan "storage" ke api.schemas).
--   Return MINIMAL: {"verified": true} atau {"verified": false,
--   "reason": "<KODE>"} — TIDAK ADA isi/metadata storage yang bocor ke
--   pemanggil. Validasi berurutan, fail-closed; HANYA service_role boleh
--   memanggil (anon/authenticated ditolak di level GRANT).
--   Kode reason: PROOF_NOT_FOUND, PROOF_BUCKET_INVALID, PROOF_PATH_INVALID,
--   PROOF_OWNER_MISMATCH, PROOF_ALREADY_USED, BOOKING_MISMATCH,
--   AMOUNT_MISMATCH.
--   CATATAN: pemeriksaan reuse (langkah 6) adalah defense-in-depth —
--   index unik payments_proof_path_unique (K12) sudah mencegah dua payment
--   berbagi satu path; cabang ini hanya terjangkau bila index dilewati.
--   BATAS PEMBUKTIAN: lolos lokal (PG16 + mock Deno) TIDAK membuktikan
--   Cloud — gerbang S-D3-cloud + uji confirm end-to-end tetap diperlukan;
--   R-1 (kolom owner_id terisi pada upload nyata) tetap UNVERIFIED.
-- ============================================================================
create or replace function public.verify_payment_proof(
  p_payment_id uuid,
  p_booking_id uuid,
  p_customer_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_amount int;
  v_total_price int;
  v_proof_path text;
  v_bucket_id text;
  v_owner_id text;
begin
  -- (1) Payment ada + milik booking yang dimaksud + booking milik customer.
  --     Ketiganya gagal -> BOOKING_MISMATCH (fail-closed; jangan bocorkan
  --     keberadaan payment/booking lewat kode yang berbeda).
  select p.amount, p.proof_storage_path, b.total_price
    into v_amount, v_proof_path, v_total_price
    from public.payments p
    join public.bookings b on b.id = p.booking_id
   where p.id = p_payment_id
     and p.booking_id = p_booking_id
     and b.customer_id = p_customer_id;
  if not found then
    return jsonb_build_object('verified', false, 'reason', 'BOOKING_MISMATCH');
  end if;

  -- (2) Bukti wajib ada (NULL/kosong = tidak ada bukti).
  if v_proof_path is null or btrim(v_proof_path) = '' then
    return jsonb_build_object('verified', false, 'reason', 'PROOF_NOT_FOUND');
  end if;

  -- (3) Format path: tepat 2 segmen, segmen 1 = customer_id,
  --     segmen 2 = <booking_id>.<ext>, ext jpg/jpeg/png/webp
  --     (case-insensitive), tolak '..' (selaras guard D3 §2).
  if v_proof_path like '%..%'
     or array_length(string_to_array(v_proof_path, '/'), 1) <> 2
     or split_part(v_proof_path, '/', 1) <> p_customer_id::text
     or split_part(v_proof_path, '/', 2) !~* ('^' || p_booking_id::text || '\.(jpg|jpeg|png|webp)$') then
    return jsonb_build_object('verified', false, 'reason', 'PROOF_PATH_INVALID');
  end if;

  -- (4) Objek harus ada di storage.objects. Bila nama path tidak ada di
  --     bucket mana pun -> PROOF_NOT_FOUND; bila ada tapi bucket-nya bukan
  --     payment_proofs -> PROOF_BUCKET_INVALID. ORDER BY mengutamakan
  --     baris payment_proofs bila nama yang sama ada di dua bucket.
  select o.bucket_id, o.owner_id
    into v_bucket_id, v_owner_id
    from storage.objects o
   where o.name = v_proof_path
   order by (o.bucket_id = 'payment_proofs') desc
   limit 1;
  if not found then
    return jsonb_build_object('verified', false, 'reason', 'PROOF_NOT_FOUND');
  end if;
  if v_bucket_id is distinct from 'payment_proofs' then
    return jsonb_build_object('verified', false, 'reason', 'PROOF_BUCKET_INVALID');
  end if;

  -- (5) Pemilik file harus customer pemesan (owner_id teks; kolom owner
  --     lama dianggap deprecated — K1/R-1).
  if v_owner_id is distinct from p_customer_id::text then
    return jsonb_build_object('verified', false, 'reason', 'PROOF_OWNER_MISMATCH');
  end if;

  -- (6) Anti-pakai-ulang: satu file hanya untuk satu pembayaran.
  if exists (select 1 from public.payments p
              where p.proof_storage_path = v_proof_path
                and p.id <> p_payment_id) then
    return jsonb_build_object('verified', false, 'reason', 'PROOF_ALREADY_USED');
  end if;

  -- (7) Nominal harus sama dengan total booking.
  if v_amount is distinct from v_total_price then
    return jsonb_build_object('verified', false, 'reason', 'AMOUNT_MISMATCH');
  end if;

  return jsonb_build_object('verified', true);
end;
$$;

-- HANYA service_role (Edge Function confirm-manual-payment). anon dan
-- authenticated TIDAK boleh memanggil RPC ini.
revoke execute on function public.verify_payment_proof(uuid, uuid, uuid) from public;
grant execute on function public.verify_payment_proof(uuid, uuid, uuid) to service_role;

-- ============================================================================
-- §16. C-H1 — GRANT tabel least-privilege untuk service_role
--   (+ celah anon/authenticated atas tabel yang dibuat di 0003+)
--   FRAGMEN — ditempel koordinator sebagai §16 baru di
--   0008_security_remediation.sql, tepat sebelum blok "AKHIR MIGRASI 0008"
--   (0008:1414). Idempotent (GRANT memang idempotent). TANPA BEGIN/COMMIT
--   (0008 sudah berjalan dalam satu transaksi via psql -1).
--
--   TEMUAN (dibuktikan dari kode, 6 Des 2026):
--   * Migrasi 0001–0008 TIDAK PERNAH memberi GRANT tabel apa pun ke
--     service_role. Satu-satunya blanket grant adalah 0002:56
--     (SELECT/INSERT/UPDATE/DELETE atas semua tabel public HANYA ke anon
--     + authenticated, dan hanya mencakup tabel yang ada saat 0002
--     dijalankan, yaitu 18 tabel 0001).
--   * Di Cloud (proyek baru pasca-perubahan default Supabase), semua
--     akses tabel via serviceClient (service_role) gagal 42501.
--   * Matriks di bawah diturunkan per handler dari pemakaian
--     serviceClient() di supabase/functions — BUKAN dari tebakan:
--     setiap baris mencantumkan bukti handler:baris.
--   * SECURITY DEFINER (transition_booking, auto_cancel_stale_pending,
--     generate_booking_code, refresh_partner_rating,
--     verify_payment_proof) berjalan sebagai owner postgres — akses
--     tabel DI DALAM fungsi itu TIDAK butuh grant service_role, dan
--     memang TIDAK diberi di sini. Yang diberi hanyalah akses LANGSUNG
--     via PostgREST (svc.from / svc.rpc) dari handler.
--   * TIDAK ADA "GRANT ALL ON ALL TABLES". TIDAK ADA grant ke PUBLIC.
--   * storage.objects: TIDAK diberi grant service_role — BUKTI:
--     confirm-manual-payment/index.ts TIDAK PERNAH query skema storage
--     (grep ".schema(" = nihil; komentar baris 261-268 + rpc baris 268);
--     satu-satunya pembaca storage.objects adalah verify_payment_proof
--     (0008 §15), SECURITY DEFINER milik postgres, yang membaca sebagai
--     owner. EXECUTE atas RPC itu sudah ada (0008:1411).
--   * Sequence: TIDAK ADA grant sequence di sini — semua PK memakai
--     gen_random_uuid() (fungsi, bukan sequence); tidak ada kolom serial
--     di 0001–0008; 0002:56 sudah memberi usage/select atas sequence
--     yang ada saat itu ke anon/authenticated, dan tidak ada sequence
--     baru dibuat setelah 0002.
--   * View partner_profiles_public: SELECT ke service_role SUDAH ada
--     (0008:1082) — tidak diulang di sini.
-- ============================================================================

-- ----------------------------------------------------------------------------
-- A. service_role — hanya tabel + operasi yang DIPAKAI Edge Functions.
--    Bukti per baris: handler:baris (supabase/functions/).
-- ----------------------------------------------------------------------------

-- users — SELECT: getAuthedUser() membaca role (_shared/supabase.ts:40),
--   dipakai 7 dari 9 function (semua kecuali xendit-webhook,
--   tile-proxy, tile-token).
--   UPDATE: admin-set-role mengubah role (admin-set-role/index.ts:83).
--   TANPA INSERT/DELETE: tidak ada handler yang membuat/menghapus user.
grant select, update on public.users to service_role;

-- bookings — SELECT saja:
--   create-payment/index.ts:50 (cek milik + status),
--   xendit-webhook/index.ts:88 (customer/partner untuk notifikasi),
--   confirm-manual-payment/index.ts:227 (customer_id/total_price),
--   request-payout tidak menyentuh bookings.
--   TANPA INSERT/UPDATE/DELETE: perubahan status HANYA lewat
--   transition_booking() (SECURITY DEFINER, owner postgres).
grant select on public.bookings to service_role;

-- payments — SELECT/INSERT/UPDATE:
--   SELECT: create-payment/index.ts:65 (idempotency),
--     xendit-webhook/index.ts:47, request-refund/index.ts:29,
--     request-payout/index.ts:61 (deteksi E-H1: payment paid),
--     confirm-manual-payment/index.ts:203.
--   INSERT: create-payment/index.ts:103.
--   UPDATE: xendit-webhook/index.ts:79,104; request-refund/index.ts:64;
--     confirm-manual-payment/index.ts:363.
--   TANPA DELETE: tidak ada handler yang menghapus payment.
grant select, insert, update on public.payments to service_role;

-- payment_events — SELECT/INSERT:
--   SELECT: xendit-webhook/index.ts:60 (cek duplikat webhook).
--   INSERT: create-payment/index.ts:118; xendit-webhook/index.ts:70,80,105;
--     request-refund/index.ts:65; confirm-manual-payment/index.ts:404.
--   TANPA UPDATE/DELETE: tabel append-only (jejak audit uang).
grant select, insert on public.payment_events to service_role;

-- notifications — INSERT/UPDATE:
--   INSERT: send-notification/index.ts:56; xendit-webhook/index.ts:93;
--     confirm-manual-payment/index.ts:424.
--   UPDATE: send-notification/index.ts:75 (push_error FCM BELUM AKTIF).
--   TANPA SELECT: satu-satunya "baca" adalah klausa RETURNING pada
--   .insert().select() di send-notification (INSERT...RETURNING hanya
--   butuh hak INSERT, bukan SELECT) — bila probe Cloud membuktikan
--   sebaliknya, tambahkan SELECT secara eksplisit di sini.
grant insert, update on public.notifications to service_role;

-- commissions — SELECT/UPDATE:
--   SELECT + UPDATE: request-payout/index.ts:35,117.
--   TANPA INSERT: baris komisi hanya dibentuk transition_booking()
--   (SECURITY DEFINER). TANPA DELETE.
grant select, update on public.commissions to service_role;

-- partner_payout_accounts — SELECT saja:
--   request-payout/index.ts:84 (rekening default terverifikasi mitra).
--   TANPA INSERT/UPDATE/DELETE via service_role: rekening dikelola
--   mitra/admin lewat RLS authenticated (lihat bagian B).
grant select on public.partner_payout_accounts to service_role;

-- admin_activity_logs — INSERT saja:
--   admin-set-role/index.ts:109; request-refund/index.ts:71;
--   request-payout/index.ts:121; confirm-manual-payment/index.ts:124,415.
--   TANPA SELECT/UPDATE/DELETE: tidak ada handler yang membaca atau
--   mengubah jejak audit; tabel append-only.
grant insert on public.admin_activity_logs to service_role;

-- tile_rate_limits — SELECT/INSERT/UPDATE/DELETE:
--   Diakses HANYA lewat RPC check_tile_rate_limit() (0007), fungsi
--   INVOKER (bukan SECURITY DEFINER), dipanggil tile-proxy + tile-token
--   via serviceClient (_shared/rate_limit.ts:37). RPC berjalan sebagai
--   service_role sehingga butuh hak tabel langsung.
--   INSERT + UPDATE: UPSERT atomik (0007:70-74, ON CONFLICT DO UPDATE).
--   DELETE: pembersihan oportunistik jendela > 1 jam (0007:87-88,
--     peluang 2% per panggilan) — TANPA DELETE, RPC gagal 42501 pada
--     panggilan yang memicu cleanup. KOREKSI terhadap brief awal yang
--     hanya menyebut SELECT/INSERT/UPDATE: DELETE WAJIB, dibuktikan
--     baris 0007:87.
--   SELECT: pembacaan balik UPSERT (RETURNING request_count) + baca
--     diagnostik; dicantumkan eksplisit agar matriks lengkap.
grant select, insert, update, delete on public.tile_rate_limits to service_role;

-- ----------------------------------------------------------------------------
-- B. authenticated — tabel 0003+ yang BELUM ter-cover grant 0002:56.
--    Hak di sini SELARAS dengan policy RLS yang sudah ada (bukan
--    pelonggaran): tanpa GRANT, policy tidak pernah bisa dilalui.
-- ----------------------------------------------------------------------------

-- partner_payout_accounts (0005) — tanpa GRANT apa pun sampai §16 ini.
--   Policy 0005: SELECT/INSERT/UPDATE oleh pemilik (via partner_profiles)
--   atau admin; TIDAK ADA policy DELETE -> TANPA DELETE.
grant select, insert, update on public.partner_payout_accounts to authenticated;

-- platform_settings (0003) — SELECT sudah ada (0008:983, diulang di
--   bagian C sebagai restatement). Policy platform_settings_admin_all
--   (0003, FOR ALL, is_admin()) tidak bisa berlaku tanpa hak tulis:
--   admin yang mengelola pengaturan lewat aplikasi butuh
--   INSERT/UPDATE/DELETE sebagai authenticated.
grant insert, update, delete on public.platform_settings to authenticated;

-- tile_rate_limits (0007) — SENGAJA TANPA GRANT untuk authenticated:
--   RLS aktif tanpa policy; RPC check_tile_rate_limit() sudah
--   REVOKE dari public + GRANT hanya ke service_role (0007, 0008:1297).
--   authenticated TIDAK BOLEH menyentuh tabel ini langsung.

-- ----------------------------------------------------------------------------
-- C. anon — restatement, BUKAN grant baru.
-- ----------------------------------------------------------------------------

-- platform_settings SELECT sudah diberikan 0008:983. Diulang di sini agar
-- §16 menjadi matriks lengkap yang dapat diaudit mandiri (bila 0008:983
-- kelak dipindah/dihapus, §16 tetap menahannya). Idempotent.
grant select on public.platform_settings to anon, authenticated;

-- ----------------------------------------------------------------------------
-- D. YANG SENGAJA TIDAK DIBERI (negative scope — diuji S-GRANT-26..34):
--   * service_role: TANPA hak apa pun atas categories, services,
--     partner_services, addresses, service_areas, customer_profiles,
--     partner_profiles, partner_documents, reviews, complaints,
--     booking_status_history, platform_settings, storage.objects.
--     (Tidak ada handler yang memakai tabel-tabel itu via serviceClient;
--     transition_booking/auto_cancel/verify_payment_proof mengaksesnya
--     sebagai owner postgres lewat SECURITY DEFINER.)
--   * service_role: TANPA DELETE atas users, bookings, payments,
--     payment_events, notifications, commissions,
--     partner_payout_accounts, admin_activity_logs.
--   * anon: TANPA hak apa pun atas partner_payout_accounts dan
--     tile_rate_limits (tidak ada policy yang bisa dilalui anon).
--   * authenticated: TANPA DELETE atas partner_payout_accounts
--     (tidak ada policy DELETE) dan TANPA hak apa pun atas
--     tile_rate_limits.
--   * PUBLIC: TANPA grant apa pun di seluruh §16.
--   CATATAN: anon MASIH memegang SELECT/INSERT/UPDATE/DELETE atas
--   18 tabel 0001 dari blanket 0002:56 — itu BUKAN dicabut di sini
--   (pencabutan blanket 0002:56 adalah pekerjaan terpisah, di luar
--   C-H1; penegaknya hari ini adalah RLS + guard trigger, bukan GRANT).
--   Karena itu tes negatif "anon tidak punya INSERT atas payments"
--   TIDAK DAPAT ditulis sebagai tes has_table_privilege (akan GAGAL
--   dengan benar) — lihat c-h1-tests.sql.
-- ============================================================================

-- ============================================================================
-- §17. A-H1 — RPC transaksional confirm_manual_payment (FASE 1, 6 Des 2026)
--   (Lihat header FRAGMEN di bawah untuk penjelasan lengkap.)
-- ============================================================================
-- FRAGMEN A-H1 — RPC confirm_manual_payment (SEWAAN FASE 1, temuan A-H1).
--   *** FRAGMEN TERPISAH — JANGAN jadikan migrasi sendiri. Koordinator
--   menempelkannya sebagai § baru di 0008_security_remediation.sql
--   (setelah §15 verify_payment_proof). Idempotent (CREATE OR REPLACE),
--   TANPA BEGIN/COMMIT — 0008 dijalankan dalam SATU transaksi
--   (psql -1, syarat K15), jadi fragmen ini ikut dalam transaksi itu.
--
--   MASALAH (A-H1): handler confirm-manual-payment memanggil RPC
--   verify_payment_proof lalu UPDATE payments SET paid sebagai DUA
--   request PostgREST terpisah — jendela TOCTOU: pelanggan bisa menukar
--   path bukti / menghapus file di antara verifikasi dan UPDATE.
--   SOLUSI: SATU RPC ini melakukan SEMUANYA dalam SATU transaksi
--   Postgres: kunci baris payment (SELECT ... FOR UPDATE), validasi
--   admin, verifikasi bukti lewat verify_payment_proof (§15, dipanggil
--   internal — logika verifikasi TIDAK diduplikasi), UPDATE paid,
--   INSERT payment_events 'paid' + admin_activity_logs + notifications.
--   Handler Edge Function kini hanya memanggil RPC ini sekali.
--
--   KETERGANTUNGAN KONTEKS (baca sebelum menilai kegagalan):
--   UPDATE di dalam RPC memicu trigger guard_payments_proof_update
--   (0006, ditulis ulang 0008 §2) yang bypass-nya adalah
--   is_service_role() ATAU is_internal(). is_service_role() membaca
--   GUC request.jwt.claims yang DIATUR PostgREST dari JWT service_role
--   pada SETIAP request — termasuk pemanggilan RPC. Jadi jalur produksi
--   (Edge Function -> PostgREST -> RPC ini, service_role) lolos guard
--   persis seperti UPDATE lama handler. Pemanggilan LANGSUNG via psql
--   HARUS mengatur dulu:
--     select set_config('request.jwt.claims', '{"role":"service_role"}', false);
--   Tanpa GUC itu guard MELEMPAR (fail-closed, transaksi batal, tidak
--   ada yang berubah) — dibuktikan R-CFM-12. Ini BUKAN bypass baru:
--   rantai kepercayaan SAMA dengan UPDATE handler sebelumnya.
--
--   FAIL-CLOSED: setiap jalur gagal mengembalikan {confirmed:false,
--   reason} TANPA mengubah apa pun; error tak terduga (mis. INSERT
--   audit gagal, guard menolak) me-RAISE sehingga seluruh transaksi
--   batal — TIDAK ADA jalur yang mengembalikan confirmed:true tanpa
--   event 'paid' + audit log + notifikasi.
--
--   RESIDUAL TOCTOU (jujur, lihat a-h1-notes.md): file bukti masih bisa
--   dihapus / ditimpa kontennya SETELAH confirm (tidak ada hash konten).
--   RPC ini menutup jendela verifikasi -> UPDATE, BUKAN jendela
--   pasca-confirm.
--
--   CATATAN PERILAKU: tanda tangan RPC ini (p_payment_id, p_admin_id)
--   TIDAK membawa `note` admin — tidak seperti handler lama yang
--   menulis note ke raw_payload event + detail log. Note tetap
--   divalidasi panjangnya di handler, tetapi TIDAK lagi tersimpan di
--   jejak audit. Bila jejak note dibutuhkan, tambahkan parameter
--   opsional p_note di revisi berikutnya (koordinator yang memutuskan).
--
--   Return: {"confirmed": true, "payment": <baris payments sesudah
--   UPDATE>} atau {"confirmed": false, "reason": "<KODE>"}.
--   Kode reason: PAYMENT_NOT_FOUND, NOT_ADMIN,
--   PAYMENT_ALREADY_PROCESSED, + seluruh reason verify_payment_proof
--   (BOOKING_MISMATCH, PROOF_NOT_FOUND, PROOF_PATH_INVALID,
--   PROOF_BUCKET_INVALID, PROOF_OWNER_MISMATCH, PROOF_ALREADY_USED,
--   AMOUNT_MISMATCH), + PROOF_VERIFICATION_FAILED (bila verify
--   mengembalikan verified=false tanpa reason — seharusnya tak terjadi).
-- ============================================================================
create or replace function public.confirm_manual_payment(
  p_payment_id uuid,
  p_admin_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_pay public.payments%rowtype;
  v_updated public.payments%rowtype;
  v_customer_id uuid;
  v_booking_code text;
  v_verify jsonb;
  v_reason text;
begin
  -- (0) p_admin_id WAJIB — NULL langsung NOT_ADMIN (jangan lanjut).
  if p_admin_id is null then
    return jsonb_build_object('confirmed', false, 'reason', 'NOT_ADMIN');
  end if;

  -- (a) Kunci baris payment. Dua pemanggilan bersamaan atas payment yang
  --     sama diserialkan di sini: yang kedua menunggu sampai yang pertama
  --     COMMIT, lalu membaca ulang (READ COMMITTED) dan melihat status
  --     'paid' pada langkah (d) — tepat satu yang berhasil.
  select * into v_pay
    from public.payments
   where id = p_payment_id
     for update;
  -- (b) Payment tidak ada.
  if not found then
    return jsonb_build_object('confirmed', false, 'reason', 'PAYMENT_NOT_FOUND');
  end if;

  -- (c) p_admin_id harus ada di public.users DAN role='admin'.
  if not exists (select 1 from public.users
                  where id = p_admin_id and role = 'admin') then
    return jsonb_build_object('confirmed', false, 'reason', 'NOT_ADMIN');
  end if;

  -- (d) Hanya unpaid/pending yang bisa dikonfirmasi.
  if v_pay.status not in ('unpaid', 'pending') then
    return jsonb_build_object('confirmed', false, 'reason', 'PAYMENT_ALREADY_PROCESSED');
  end if;

  -- (e) Verifikasi bukti lewat RPC yang sama (§15) — JANGAN duplikasi
  --     logika verifikasi. booking_id + customer_id diambil dari baris
  --     payment/booking yang sudah dikunci/diambil di atas. Bila booking
  --     tidak ada, v_customer_id NULL dan verify mengembalikan
  --     BOOKING_MISMATCH (fail-closed; FK membuat ini hampir tak
  --     terjangkau lewat API).
  select b.customer_id, b.booking_code
    into v_customer_id, v_booking_code
    from public.bookings b
   where b.id = v_pay.booking_id;
  v_verify := public.verify_payment_proof(p_payment_id, v_pay.booking_id, v_customer_id);
  if (v_verify ->> 'verified')::boolean is not true then
    v_reason := coalesce(v_verify ->> 'reason', 'PROOF_VERIFICATION_FAILED');
    return jsonb_build_object('confirmed', false, 'reason', v_reason);
  end if;

  -- (f) UPDATE dengan guard status di WHERE (sabuk + penahan): 0 baris
  --     berarti status berubah di antara (d) dan sini (race) — kembalikan
  --     PAYMENT_ALREADY_PROCESSED, jangan lanjut ke INSERT.
  update public.payments
     set status = 'paid',
         paid_at = now(),
         confirmed_by = p_admin_id
   where id = p_payment_id
     and status in ('unpaid', 'pending')
  returning * into v_updated;
  if not found then
    return jsonb_build_object('confirmed', false, 'reason', 'PAYMENT_ALREADY_PROCESSED');
  end if;

  -- (g) Jejak audit + notifikasi — DALAM transaksi yang sama. Bila satu
  --     INSERT gagal, exception membatalkan SELURUH transaksi (termasuk
  --     UPDATE di atas): tidak ada lagi keadaan "sudah paid tapi jejak
  --     tidak lengkap" (CONFIRM_LOGGED_INCOMPLETE di handler lama).
  --     proof_owner_id = customer_id booking (verify sudah membuktikan
  --     owner file = customer pemesan; verify TIDAK mengembalikan
  --     metadata storage apa pun).
  insert into public.payment_events
    (payment_id, event_type, gateway_status, raw_payload)
  values
    (p_payment_id, 'paid', 'manual_transfer_confirmed_by_admin',
     jsonb_build_object(
       'confirmed_by', p_admin_id,
       'proof_storage_path', v_pay.proof_storage_path,
       'proof_verified', true,
       'proof_bucket', 'payment_proofs',
       'proof_owner_id', v_customer_id
     ));

  insert into public.admin_activity_logs
    (admin_id, action, target_type, target_id, detail)
  values
    (p_admin_id, 'confirm_manual_payment', 'payment', p_payment_id,
     jsonb_build_object(
       'amount', v_pay.amount,
       'proof_verified', true,
       'proof_bucket', 'payment_proofs',
       'proof_owner_id', v_customer_id
     ));

  -- Notifikasi in-app pelanggan (FCM BELUM AKTIF; sama seperti handler
  -- lama). INSERT ... SELECT: bila booking entah bagaimana hilang,
  -- tidak ada baris yang disisipkan — tetapi langkah (e) sudah gagal
  -- lebih dulu dalam keadaan itu, jadi baris ini selalu tersisip di
  -- jalur sukses.
  insert into public.notifications
    (user_id, booking_id, title, body, type)
  select v_customer_id, v_pay.booking_id, 'Transfer diterima',
         'Transfer bank untuk pesanan ' || v_booking_code || ' sudah dikonfirmasi admin.',
         'payment'
    from public.bookings b
   where b.id = v_pay.booking_id;

  -- (h) Sukses — SATU-SATUNYA jalur confirmed:true, dan hanya tercapai
  --     setelah UPDATE + ketiga INSERT di atas berhasil.
  return jsonb_build_object('confirmed', true, 'payment', to_jsonb(v_updated));
end;
$$;

-- HANYA service_role (Edge Function confirm-manual-payment). anon dan
-- authenticated TIDAK boleh memanggil RPC ini (pola yang sama seperti
-- verify_payment_proof §15; koordinator menyesuaikan penempatan akhir
-- di matriks §14 bila diperlukan).
revoke execute on function public.confirm_manual_payment(uuid, uuid) from public;
grant execute on function public.confirm_manual_payment(uuid, uuid) to service_role;

-- ============================================================================
-- §18. E-H1 — Setting require_paid_before_completed (default false)
--   (FASE 1, 6 Des 2026). INSERT default 'false' = perilaku TIDAK BERUBAH.
--   Helper require_paid_before_completed() ada di §7; guard di §6.
--   Idempotent (ON CONFLICT DO NOTHING). TANPA BEGIN/COMMIT.
--   PERINGATAN: mengubah nilai ini menjadi 'true' MEMBLOKIR SEMUA booking
--   tunai sampai jalur konfirmasi tunai diputuskan Riki — lihat §6.
-- ============================================================================
-- ---------- Bagian A: setting (default false = perilaku tidak berubah) ----------
insert into public.platform_settings (key, value, description) values
  ('require_paid_before_completed', 'false',
   'E-H1: bila true, transition_booking menolak in_progress -> completed bila booking belum punya payment berstatus paid. Default false = perilaku saat ini (completed tanpa paid tetap lolos). PERINGATAN: true MEMBLOKIR SEMUA booking tunai sampai jalur konfirmasi tunai diputuskan Riki — tunai tidak punya jalur menjadi paid hari ini.')
on conflict (key) do nothing;

-- ============================================================================
-- AKHIR MIGRASI 0008. Verifikasi pasca-deploy (Cloud, gerbang — BUKAN di sini):
--   S-A3: owner 9 SECURITY DEFINER = postgres; search_path='' di pg_proc.
--   (FASE 1: 9 = 8 lama + confirm_manual_payment §17; helper E-H1
--   require_paid_before_completed INVOKER, bukan definer.)
--   S-C1-force: pg_class.relforcerowsecurity = false (partner_profiles).
--   S-D3-cloud: owner_id terisi pada upload nyata di sewaan-dev.
--   S-B2-pooler: probe session_user via PostgREST = 'authenticator'.
-- ============================================================================
