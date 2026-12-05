// SEWAAN — Helper token sesi HMAC untuk tile-proxy / tile-token.
// Modul MURNI (tanpa import Deno): memakai Web Crypto global saja,
// sehingga bisa diuji dengan Deno.test. JANGAN PERNAH log token lengkap,
// secret, atau IP mentah di modul ini maupun di pemakainya.
//
// Desain token (format v1):
//   v1.<exp>.<aud>.<ip_hash>.<sig>
//   - exp      : Unix detik kedaluwarsa (diterbitkan + 600 detik).
//   - aud      : audience tetap "sewaan-tile" (mencegah token dipakai
//                di layanan lain bila secret bocor ke konteks lain).
//   - ip_hash  : 16 karakter hex pertama SHA-256("sewaan-tile:<ip>").
//                Mengikat token ke IP peminta tanpa menyimpan IP di token.
//   - sig      : HMAC-SHA256 hex memakai secret server-side
//                TILE_TOKEN_SECRET atas string "v1.<exp>.<aud>.<ip_hash>".
// Verifikasi signature memakai crypto.subtle.verify (perbandingan
// timing-safe di dalam implementasi Web Crypto), BUKAN string ==.
//
// Keterbatasan (jujur, untuk prototipe ini):
//   - Token diteruskan sebagai query ?t= karena tile dimuat <img>.
//     Token bisa terlihat di URL (riwayat browser / log server pihak
//     ketiga); risikonya ditekan oleh masa berlaku 10 menit + ikatan IP.
//   - Endpoint tile-token saat ini TANPA JWT pengguna (belum ada
//     autentikasi pengguna di prototipe). Perlindungannya adalah ikatan
//     IP + audience + masa berlaku singkat + rate limit penerbitan
//     (10/menit/IP, lebih ketat dari rate limit tile 300/menit/IP).
//     Ini BUKAN autentikasi pengguna. Di aplikasi penuh, endpoint
//     tile-token WAJIB memakai verify-jwt Supabase Auth.

export const TOKEN_TTL_SECONDS = 600;
export const TOKEN_AUDIENCE = "sewaan-tile";
const TOKEN_VERSION = "v1";

/** SHA-256 hex (64 karakter) dari string. */
export async function sha256Hex(input: string): Promise<string> {
  const data = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(input),
  );
  return [...new Uint8Array(data)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/** Hash IP untuk token (16 hex pertama; domain terpisah dari rate limit). */
export async function ipHash(ip: string): Promise<string> {
  return (await sha256Hex(`sewaan-tile:${ip}`)).slice(0, 16);
}

/** Hash IP untuk tabel rate limit (64 hex penuh; domain terpisah). */
export async function rateLimitIpHash(ip: string): Promise<string> {
  return sha256Hex(`sewaan-tile-rate:${ip}`);
}

/** HMAC-SHA256 hex memakai secret server-side. */
export async function hmacHex(secret: string, message: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const sig = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(message),
  );
  return [...new Uint8Array(sig)]
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
}

/** Ubah string hex menjadi bytes (asumsi input sudah tervalidasi hex). */
function hexToBytes(hex: string): Uint8Array {
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  }
  return out;
}

/**
 * Verifikasi HMAC secara timing-safe lewat crypto.subtle.verify
 * (perbandingan signature dilakukan di dalam Web Crypto).
 */
export async function hmacVerify(
  secret: string,
  message: string,
  sigHex: string,
): Promise<boolean> {
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["verify"],
  );
  return await crypto.subtle.verify(
    "HMAC",
    key,
    hexToBytes(sigHex) as BufferSource,
    new TextEncoder().encode(message),
  );
}

/** Perbandingan string waktu-konstan (untuk aud / ip_hash, bukan signature). */
export function constantTimeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) {
    diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  }
  return diff === 0;
}

/** Terbitkan token sesi tile untuk satu IP. */
export async function issueTileToken(
  secret: string,
  ip: string,
): Promise<{ token: string; expiresAt: number }> {
  const expiresAt = Math.floor(Date.now() / 1000) + TOKEN_TTL_SECONDS;
  const hash = await ipHash(ip);
  const payload = `${TOKEN_VERSION}.${expiresAt}.${TOKEN_AUDIENCE}.${hash}`;
  const sig = await hmacHex(secret, payload);
  return { token: `${payload}.${sig}`, expiresAt };
}

export type TokenCheck =
  | { ok: true }
  | { ok: false; reason: "format" | "expired" | "audience" | "ip" | "signature" };

/**
 * Verifikasi token: format, kedaluwarsa, audience, ikatan IP,
 * lalu signature HMAC (crypto.subtle.verify — timing-safe).
 */
export async function verifyTileToken(
  secret: string,
  token: string,
  ip: string,
): Promise<TokenCheck> {
  const parts = token.split(".");
  if (parts.length !== 5 || parts[0] !== TOKEN_VERSION) {
    return { ok: false, reason: "format" };
  }
  const [, expStr, aud, hash, sig] = parts;
  if (
    !/^\d+$/.test(expStr) ||
    !/^[a-z0-9-]+$/.test(aud) ||
    !/^[0-9a-f]{16}$/.test(hash) ||
    !/^[0-9a-f]{64}$/.test(sig)
  ) {
    return { ok: false, reason: "format" };
  }
  const exp = Number(expStr);
  if (exp <= Math.floor(Date.now() / 1000)) {
    return { ok: false, reason: "expired" };
  }
  if (!constantTimeEqual(aud, TOKEN_AUDIENCE)) {
    return { ok: false, reason: "audience" };
  }
  const expectedHash = await ipHash(ip);
  if (!constantTimeEqual(hash, expectedHash)) {
    return { ok: false, reason: "ip" };
  }
  const payload = `${TOKEN_VERSION}.${exp}.${aud}.${hash}`;
  const sigOk = await hmacVerify(secret, payload, sig);
  if (!sigOk) {
    return { ok: false, reason: "signature" };
  }
  return { ok: true };
}
