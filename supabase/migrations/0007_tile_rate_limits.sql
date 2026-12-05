-- ============================================================================
-- SEWAAN — Migrasi 0007: Rate limiting berbasis tabel untuk tile-proxy
-- Sumber: Perintah Riki 5 Des 2026 (hardening proxy tile CARTO, pilihan b).
--
-- Masalah yang diperbaiki:
--   Rate limit in-memory di Edge Function hilang saat instance restart /
--   scale, sehingga batas 300 request/menit/IP tidak benar-benar berjalan
--   di semua instance. Migrasi ini memindahkan hitungan ke tabel Postgres
--   agar tahan restart dan atomik (satu UPSERT per pengecekan).
--
-- Desain:
--   - Tabel tile_rate_limits hanya menyimpan HASH SHA-256 dari IP
--     (ip_hash), TIDAK PERNAH menyimpan IP mentah. Scope 'tile' untuk
--     tile-proxy dan 'token' untuk tile-token (satu tabel, dua pemakai).
--   - Satu jendela = 1 menit kalender (date_trunc('minute', now())).
--   - Fungsi check_tile_rate_limit() melakukan UPSERT atomik dan
--     mengembalikan allowed / jumlah / retry_after_seconds. Bila fungsi
--     ini gagal dipanggil (mis. DB tidak terjangkau), Edge Function
--     WAJIB FAIL CLOSED (tolak 503) — jangan pernah lolos tanpa
--     rate limit.
--   - RLS AKTIF tanpa policy untuk anon/authenticated: tabel ini hanya
--     diakses via service role (bypass RLS) dari dalam Edge Function.
--     Fungsi RPC hanya boleh dieksekusi service_role (revoke public).
--   - Pembersihan baris lama: OPORTUNISTIK di dalam fungsi (peluang 2%
--     per panggilan menghapus jendela > 1 jam). pg_cron BELUM
--     terverifikasi ketersediaannya di Supabase Free (hanya disebut
--     sebagai rencana Phase 8 di migrasi 0003), jadi JANGAN mengklaim
--     pg_cron berjalan sebelum diaktifkan + diverifikasi di Dashboard.
--     Pembersihan oportunistik cukup untuk prototipe karena satu baris
--     per IP per menit per scope — tabel tetap kecil.
-- ============================================================================

-- ---------- Tabel hitungan rate limit ----------
create table if not exists tile_rate_limits (
  ip_hash text not null,
  scope text not null check (scope in ('tile', 'token')),
  window_start timestamptz not null,
  request_count integer not null default 1 check (request_count >= 0),
  primary key (ip_hash, scope, window_start)
);
comment on table tile_rate_limits is
  'Hitungan rate limit tile-proxy/tile-token. ip_hash = SHA-256 hex dari IP (bukan IP mentah). Satu baris per IP per scope per menit.';

create index if not exists tile_rate_limits_cleanup_idx
  on tile_rate_limits (window_start);

-- RLS aktif; TIDAK ADA policy -> anon/authenticated tidak bisa baca/tulis.
-- Hanya service role (bypass RLS) dari Edge Function yang memakai tabel ini.
alter table tile_rate_limits enable row level security;

-- ---------- Fungsi pengecekan atomik ----------
create or replace function check_tile_rate_limit(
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
  -- UPSERT atomik: satu statement, aman dari race antar instance.
  insert into tile_rate_limits (ip_hash, scope, window_start, request_count)
    values (p_ip_hash, p_scope, v_window, 1)
    on conflict (ip_hash, scope, window_start)
    do update set request_count = tile_rate_limits.request_count + 1
    returning tile_rate_limits.request_count into v_count;

  if v_count > p_limit then
    -- Sisa detik sampai jendela menit ini berakhir.
    v_retry := 60 - extract(second from now())::integer;
    if v_retry < 1 then v_retry := 1; end if;
    return query select false, v_count, v_retry;
    return;
  end if;

  -- Pembersihan oportunistik (peluang 2% per panggilan): hapus jendela
  -- lebih dari 1 jam agar tabel tidak tumbuh tanpa batas. Bukan pg_cron.
  if random() < 0.02 then
    delete from tile_rate_limits
      where window_start < now() - interval '1 hour';
  end if;

  return query select true, v_count, 0;
  return;
end;
$$;

-- Kunci eksekusi: hanya service_role. Anon/authenticated TIDAK BOLEH
-- memanggil RPC ini langsung (mencegah pengurasan anggaran rate limit).
revoke execute on function check_tile_rate_limit(text, text, integer) from public;
grant execute on function check_tile_rate_limit(text, text, integer) to service_role;
alter function check_tile_rate_limit(text, text, integer) set search_path = public;
comment on function check_tile_rate_limit(text, text, integer) is
  'Rate limit atomik tile-proxy/tile-token. Fail closed: bila RPC gagal, Edge Function menolak 503.';
