// SEWAAN — Edge Function: tile-proxy (HARDENED v2)
// Proxy tile CARTO Basemaps Voyager (dan varian light_all / dark_all)
// untuk peta Leaflet di aplikasi SEWAAN.
//
// KEBIJAKAN KEAMANAN (mengikat):
//  - Kunci API CARTO HANYA dibaca dari server-side Secret CARTO_API_KEY
//    (Deno.env). Kunci TIDAK PERNAH ada di source code, browser, APK,
//    log, atau repository. Jangan pernah menulis nilai kunci apa pun
//    di file ini.
//  - Kunci yang pernah terekspos HARUS dirotasi di dashboard CARTO
//    (buat kunci baru, cabut kunci lama) — fungsi ini tidak bisa
//    memperbaiki kunci yang sudah bocor.
//  - Akses berlapis (tidak ada satu gerbang tunggal):
//      1) Token sesi HMAC (?t=) — diterbitkan tile-token, berlaku
//         10 menit, audience "sewaan-tile", terikat hash IP peminta,
//         signature diverifikasi timing-safe (crypto.subtle.verify).
//         Tanpa token valid: 401. Referer BUKAN satu-satunya mekanisme.
//      2) Validasi parameter ketat SEBELUM fetch (style allowlist,
//         z 0-20, x/y dalam 0..2^z-1, suffix .png/@2x.png, query
//         hanya ?t=). Upstream HARDCODE ke basemaps.cartocdn.com —
//         bukan open proxy: tidak ada host/path/URL pemanggil yang
//         diteruskan, tidak ada header/kredensial pengguna yang
//         diteruskan ke upstream (hanya User-Agent proxy sendiri).
//      3) Pemeriksaan Referer/Origin (allowlist dari Secret
//         CARTO_ALLOWED_REFERERS) sebagai lapisan tambahan.
//      4) Rate limiting berbasis TABEL Postgres (migrasi 0007):
//         300 request/menit/IP (scope 'tile'), UPSERT atomik,
//         tahan restart. Bila pengecekan gagal: FAIL CLOSED (503).
//      5) Respons upstream dibatasi: timeout 10 detik, hanya
//         Content-Type image/png yang diteruskan, ukuran maksimum
//         1 MB (lebih dari itu ditolak 502).
//    Fungsi ini di-deploy TANPA verifikasi JWT
//    (supabase functions deploy tile-proxy --no-verify-jwt) karena
//    Leaflet memuat tile lewat <img> dan tidak bisa mengirim header
//    Authorization. Jangan aktifkan verifikasi JWT untuk fungsi ini
//    tanpa mengubah cara client memuat tile.
//  - IP binding adalah defense-in-depth, BUKAN identitas: IP diambil
//    dari entri terakhir x-forwarded-for (yang ditambahkan edge
//    tepercaya) dan dapat dipengaruhi rantai proxy/NAT di hulu.
//    Lihat _shared/tile_validate.ts (clientIp) untuk batasannya.
//
// STATUS ZERO BUDGET (Rp0):
//  - Supabase Free: 500.000 invokasi Edge Function/bulan.
//    ~15 tile + 1 token per tampilan peta (~16 invokasi)
//    -> ~31.000 tampilan peta/bulan (BATAS YANG MENGIKAT).
//  - CARTO gratis komersial: 1.000.000 tile/bulan
//    -> ~66.000 tampilan peta/bulan.
//  - Tidak ada layanan berbayar yang diaktifkan fungsi ini.
//
// Pemanggil: Leaflet di aplikasi SEWAAN (GET), SETELAH mengambil token
// dari tile-token:
//   /functions/v1/tile-proxy/voyager/{z}/{x}/{y}.png?t=<token>
//   /functions/v1/tile-proxy/{z}/{x}/{y}.png?t=<token> (style default)
//   Retina: {y}@2x.png (mis. 123@2x.png)
// Integrasi Leaflet ke URL proxy ini dilakukan SETELAH deployment dan
// pengujian — bukan sekarang. Fallback alamat + koordinat manual (D9)
// tetap bekerja tanpa peta.

import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { error, handleOptions } from "../_shared/http.ts";
import { verifyTileToken } from "../_shared/token.ts";
import {
  parseTilePath,
  parseTileQuery,
  maskIp,
  clientIp,
} from "../_shared/tile_validate.ts";
import { checkRateLimit } from "../_shared/rate_limit.ts";

// ============================================================
// Konfigurasi
// ============================================================
const TILE_RATE_MAX = 300; // request/menit/IP (scope 'tile')

// Upstream HARDCODE — satu-satunya host yang boleh dihubungi.
// Tidak ada parameter host/path/URL dari pemanggil yang diteruskan.
const UPSTREAM_HOST = "https://basemaps.cartocdn.com";

// Timeout upstream (ms) agar request gantung tidak menahan worker.
const UPSTREAM_TIMEOUT_MS = 10_000;

// Ukuran maksimum tile yang diteruskan (1 MB). Tile PNG CARTO normalnya
// puluhan KB; respons lebih besar dari ini ditolak 502.
const MAX_TILE_BYTES = 1_000_000;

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
 * Periksa apakah hostname pemanggil ada di allowlist.
 * Entri allowlist cocok persis atau sebagai subdomain
 * (mis. entri "muse.ai" mengizinkan "muse.ai" dan "x.muse.ai").
 * Ini LAPISAN TAMBAHAN, bukan satu-satunya autentikasi (lihat token HMAC).
 */
function refererAllowed(hostname: string | null): boolean {
  const allowAny = Deno.env.get("CARTO_ALLOW_ANY_REFERER") === "true";
  if (allowAny) {
    // HANYA untuk pengujian lokal. TIDAK AMAN untuk produksi.
    console.warn(
      "[tile-proxy] CARTO_ALLOW_ANY_REFERER=true aktif — pemeriksaan Referer dimatikan. Jangan pakai di produksi.",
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

/** Log aman: hanya z/x/y/style, status, dan IP yang disamarkan. TIDAK PERNAH kunci/token/URL. */
function logTile(
  style: string,
  z: number,
  x: number,
  y: number,
  status: number,
  ip: string,
) {
  console.log(
    JSON.stringify({
      fn: "tile-proxy",
      style,
      z,
      x,
      y,
      status,
      ip: maskIp(ip),
    }),
  );
}

/**
 * Baca body upstream dengan batas ukuran. Mengembalikan null bila
 * ukuran melebihi MAX_TILE_BYTES (pemanggil menjawab 502).
 * Membaca streaming agar respons raksasa tidak memenuhi memori.
 */
async function readUpstreamCapped(
  res: Response,
): Promise<Uint8Array<ArrayBuffer> | null> {
  const declared = res.headers.get("content-length");
  if (declared !== null) {
    const n = Number(declared);
    if (!Number.isFinite(n) || n > MAX_TILE_BYTES) return null;
  }
  if (!res.body) return null;
  const reader = res.body.getReader();
  const chunks: Uint8Array<ArrayBuffer>[] = [];
  let total = 0;
  try {
    while (true) {
      const { done, value } = await reader.read();
      if (done) break;
      if (value) {
        total += value.byteLength;
        if (total > MAX_TILE_BYTES) {
          await reader.cancel();
          return null;
        }
        chunks.push(value as Uint8Array<ArrayBuffer>);
      }
    }
  } finally {
    reader.releaseLock();
  }
  const out = new Uint8Array(total);
  let off = 0;
  for (const c of chunks) {
    out.set(c, off);
    off += c.byteLength;
  }
  return out;
}

// ============================================================
// Handler (diekspos untuk Deno.test; serve() di bawah)
// ============================================================
export async function handleTileProxy(req: Request): Promise<Response> {
  const opt = handleOptions(req);
  if (opt) return opt;

  const ip = clientIp(req);

  try {
    if (req.method !== "GET") {
      return error("Hanya GET", 405);
    }

    const url = new URL(req.url);

    // --- 1. Token sesi HMAC (?t=) — gerbang utama, SEBELUM validasi
    //        parameter dan SEBELUM ke CARTO. Tanpa token valid: 401.
    //        Token TIDAK PERNAH ditulis ke log.
    const query = parseTileQuery(url.searchParams);
    if (!query.ok) {
      return error(query.error, 400);
    }
    const tokenSecret = Deno.env.get("TILE_TOKEN_SECRET");
    if (!tokenSecret) {
      console.error("[tile-proxy] Secret TILE_TOKEN_SECRET belum diatur");
      return error("Proxy tile belum dikonfigurasi", 500);
    }
    if (!query.token) {
      return error("Token tile tidak valid", 401);
    }
    const tokenCheck = await verifyTileToken(tokenSecret, query.token, ip);
    if (!tokenCheck.ok) {
      // Alasan TIDAK dirinci ke client (format/kedaluwarsa/audience/IP/
      // signature sama-sama 401) agar tidak memberi petunjuk penyerang.
      return error("Token tile tidak valid", 401);
    }

    // --- 2. Validasi parameter path (style/z/x/y/retina) ---
    const parsed = parseTilePath(url.pathname);
    if (!parsed.ok) {
      return error(parsed.error, 400);
    }
    const { style, z, x, y, retina } = parsed.value;
    const retinaSuffix = retina ? "@2x" : "";

    // --- 3. Pemeriksaan Referer/Origin (lapisan tambahan) ---
    const hostname = requestHostname(req);
    if (!refererAllowed(hostname)) {
      logTile(style, z, x, y, 403, ip);
      return error("Referer tidak diizinkan", 403);
    }

    // --- 4. Rate limiting berbasis tabel (scope 'tile', 300/menit/IP).
    //        FAIL CLOSED: bila pengecekan gagal, tolak 503.
    const limit = await checkRateLimit(ip, "tile", TILE_RATE_MAX);
    if (!limit.ok) {
      console.error("[tile-proxy] rate limit gagal diperiksa — fail closed");
      logTile(style, z, x, y, 503, ip);
      return error("Layanan sementara tidak tersedia", 503);
    }
    if (!limit.allowed) {
      logTile(style, z, x, y, 429, ip);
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

    // --- 5. Kunci hanya dari server-side Secret (tidak pernah di-log) ---
    const apiKey = Deno.env.get("CARTO_API_KEY");
    if (!apiKey) {
      console.error("[tile-proxy] Secret CARTO_API_KEY belum diatur");
      logTile(style, z, x, y, 500, ip);
      return error("Proxy tile belum dikonfigurasi", 500);
    }

    // --- 6. Teruskan ke upstream CARTO (host hardcode, tanpa
    //        parameter pemanggil apa pun selain style/z/x/y/retina
    //        yang sudah divalidasi; TIDAK ADA header/kredensial
    //        pengguna yang diteruskan — hanya User-Agent proxy) ---
    const upstreamUrl =
      `${UPSTREAM_HOST}/rastertiles/${style}/${z}/${x}/${y}${retinaSuffix}.png?key=${encodeURIComponent(apiKey)}`;
    let upstream: Response;
    try {
      upstream = await fetch(upstreamUrl, {
        headers: { "User-Agent": "SEWAAN-tile-proxy/2.0" },
        signal: AbortSignal.timeout(UPSTREAM_TIMEOUT_MS),
      });
    } catch {
      logTile(style, z, x, y, 502, ip);
      return error("Gagal memuat tile", 502);
    }
    if (!upstream.ok) {
      logTile(style, z, x, y, 502, ip);
      return error("Gagal memuat tile", 502);
    }
    const contentType = upstream.headers.get("content-type") ?? "";
    if (!contentType.startsWith("image/png")) {
      logTile(style, z, x, y, 502, ip);
      return error("Gagal memuat tile", 502);
    }
    const body = await readUpstreamCapped(upstream);
    if (body === null) {
      logTile(style, z, x, y, 502, ip);
      return error("Gagal memuat tile", 502);
    }

    logTile(style, z, x, y, 200, ip);
    return new Response(body, {
      status: 200,
      headers: {
        "Content-Type": "image/png",
        "Cache-Control": "public, max-age=86400",
        "X-Content-Type-Options": "nosniff",
      },
    });
  } catch (e) {
    // Pesan error generik ke client; jangan bocorkan detail internal.
    console.error("[tile-proxy] error:", e instanceof Error ? e.message : "unknown");
    return error("Kesalahan server", 500);
  }
}

if (import.meta.main) {
  serve(handleTileProxy);
}
