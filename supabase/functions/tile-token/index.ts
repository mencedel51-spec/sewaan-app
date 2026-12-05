// SEWAAN — Edge Function: tile-token (HARDENED v2)
// Menerbitkan token sesi HMAC singkat untuk tile-proxy.
//
// KEBIJAKAN KEAMANAN (mengikat):
//  - Token diterbitkan HANYA dari secret server-side TILE_TOKEN_SECRET
//    (Deno.env) — secret TERPISAH dari CARTO_API_KEY. Keduanya hanya
//    dari Supabase Secrets. TIDAK PERNAH ada nilai secret di source,
//    log, respons error, atau pesan diagnostik.
//  - Token: v1.<exp>.<aud>.<ip_hash>.<sig> — berlaku 10 menit,
//    audience tetap "sewaan-tile", terikat hash IP peminta, signature
//    HMAC-SHA256. Lihat _shared/token.ts.
//  - Penerbitan token di-rate-limit TERPISAH dan LEBIH KETAT dari tile:
//    10 token/menit/IP (scope 'token', tabel tile_rate_limits, migrasi
//    0007). Bila pengecekan gagal: FAIL CLOSED (503).
//  - Pemeriksaan Referer/Origin (allowlist CARTO_ALLOWED_REFERERS)
//    sebagai lapisan tambahan.
//  - Fungsi ini di-deploy TANPA verifikasi JWT
//    (supabase functions deploy tile-token --no-verify-jwt) karena
//    prototipe BELUM punya autentikasi pengguna. Ini BUKAN autentikasi
//    pengguna: perlindungan di sini adalah ikatan IP + audience +
//    masa berlaku singkat + rate limit. Di aplikasi penuh, endpoint
//    ini WAJIB memakai verify-jwt Supabase Auth.
//  - IP binding adalah defense-in-depth, BUKAN identitas (lihat
//    _shared/tile_validate.ts — clientIp).
//
// Pemakaian (client):
//   POST /functions/v1/tile-token  ->  { "token": "...", "expires_at": 123 }
//   Lalu Leaflet memakai token itu sebagai ?t=<token> pada URL tile-proxy
//   sampai kedaluwarsa (ambil token baru bila perlu).
// Integrasi Leaflet dilakukan SETELAH deployment dan pengujian —
// bukan sekarang. Fallback alamat + koordinat manual (D9) tidak berubah.

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { error, json, handleOptions, readBody } from "../_shared/http.ts";
import { issueTileToken } from "../_shared/token.ts";
import { maskIp, clientIp } from "../_shared/tile_validate.ts";
import { checkRateLimit } from "../_shared/rate_limit.ts";

// ============================================================
// Konfigurasi
// ============================================================
// Batas penerbitan token: 10/menit/IP — jauh lebih ketat dari tile
// (300/menit/IP) agar endpoint ini tidak bisa dipakai membanjiri
// penerbitan token tanpa batas.
const TOKEN_RATE_MAX = 10;

// ============================================================
// Helper
// ============================================================

/** Ambil hostname dari header Referer/Origin. Null bila tidak ada/tidak valid. */
function requestHostname(req: Request): string | null {
  const value = req.headers.get("referer") ?? req.headers.get("origin") ?? "";
  if (!value) return null;
  try {
    return new URL(value).hostname.toLowerCase();
  } catch {
    return null;
  }
}

/**
 * Periksa apakah hostname pemanggil ada di allowlist (lapisan tambahan).
 * Entri cocok persis atau sebagai subdomain.
 */
function refererAllowed(hostname: string | null): boolean {
  const allowAny = Deno.env.get("CARTO_ALLOW_ANY_REFERER") === "true";
  if (allowAny) {
    // HANYA untuk pengujian lokal. TIDAK AMAN untuk produksi.
    console.warn(
      "[tile-token] CARTO_ALLOW_ANY_REFERER=true aktif — pemeriksaan Referer dimatikan. Jangan pakai di produksi.",
    );
    return true;
  }
  const raw = Deno.env.get("CARTO_ALLOWED_REFERERS") ?? "";
  const allowed = raw
    .split(",")
    .map((d) => d.trim().toLowerCase())
    .filter(Boolean);
  if (allowed.length === 0 || hostname === null) return false;
  return allowed.some(
    (d) => hostname === d || hostname.endsWith(`.${d}`),
  );
}

// ============================================================
// Handler (diekspos untuk Deno.test; serve() di bawah)
// ============================================================
export async function handleTileToken(req: Request): Promise<Response> {
  const opt = handleOptions(req);
  if (opt) return opt;

  const ip = clientIp(req);

  try {
    if (req.method !== "POST") {
      return error("Hanya POST", 405);
    }
    // Body tidak dipakai (IP diambil dari request); bila ada body,
    // harus JSON valid agar tidak ada data tak terduga yang diproses.
    await readBody<Record<string, unknown>>(req);

    // --- 1. Pemeriksaan Referer/Origin (lapisan tambahan) ---
    const hostname = requestHostname(req);
    if (!refererAllowed(hostname)) {
      console.log(JSON.stringify({ fn: "tile-token", status: 403, ip: maskIp(ip) }));
      return error("Referer tidak diizinkan", 403);
    }

    // --- 2. Rate limit penerbitan token (scope 'token', 10/menit/IP).
    //        FAIL CLOSED: bila pengecekan gagal, tolak 503.
    const limit = await checkRateLimit(ip, "token", TOKEN_RATE_MAX);
    if (!limit.ok) {
      console.error("[tile-token] rate limit gagal diperiksa — fail closed");
      console.log(JSON.stringify({ fn: "tile-token", status: 503, ip: maskIp(ip) }));
      return error("Layanan sementara tidak tersedia", 503);
    }
    if (!limit.allowed) {
      console.log(JSON.stringify({ fn: "tile-token", status: 429, ip: maskIp(ip) }));
      return new Response(
        JSON.stringify({ error: "Terlalu banyak permintaan", code: "SEWAAN_ERROR" }),
        {
          status: 429,
          headers: {
            "Content-Type": "application/json",
            "Retry-After": String(limit.retryAfter),
          },
        },
      );
    }

    // --- 3. Secret hanya dari server-side (tidak pernah di-log) ---
    const tokenSecret = Deno.env.get("TILE_TOKEN_SECRET");
    if (!tokenSecret) {
      console.error("[tile-token] Secret TILE_TOKEN_SECRET belum diatur");
      console.log(JSON.stringify({ fn: "tile-token", status: 500, ip: maskIp(ip) }));
      return error("Penerbit token belum dikonfigurasi", 500);
    }

    // --- 4. Terbitkan token (nilai token TIDAK PERNAH ditulis ke log) ---
    const { token, expiresAt } = await issueTileToken(tokenSecret, ip);
    console.log(JSON.stringify({ fn: "tile-token", status: 200, ip: maskIp(ip) }));
    return json({ token, expires_at: expiresAt });
  } catch (e) {
    // Pesan error generik ke client; jangan bocorkan detail internal.
    console.error("[tile-token] error:", e instanceof Error ? e.message : "unknown");
    return error("Kesalahan server", 500);
  }
}

if (import.meta.main) {
  serve(handleTileToken);
}
