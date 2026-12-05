// SEWAAN — Rate limiting berbasis tabel Postgres untuk tile-proxy /
// tile-token. Menggantikan rate limit in-memory (hilang saat restart).
// Satu-satunya jalan: RPC check_tile_rate_limit() (migrasi 0007) yang
// melakukan UPSERT atomik per IP (hash) per scope per menit.
//
// FAIL CLOSED: bila RPC gagal (DB tidak terjangkau, Secret belum diatur,
// hasil kosong), kembalikan { error: true } dan pemanggil WAJIB menolak
// dengan 503 — jangan pernah lolos tanpa rate limit.

import { serviceClient } from "./supabase.ts";
import { rateLimitIpHash } from "./token.ts";

export type RateLimitScope = "tile" | "token";

export type RateLimitResult =
  | { ok: true; allowed: boolean; retryAfter: number }
  | { ok: false };

export async function checkRateLimit(
  ip: string,
  scope: RateLimitScope,
  limit: number,
): Promise<RateLimitResult> {
  let svc;
  try {
    svc = serviceClient();
  } catch {
    // Secret SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY belum diatur.
    return { ok: false };
  }
  let hash: string;
  try {
    hash = await rateLimitIpHash(ip);
  } catch {
    return { ok: false };
  }
  const { data, error } = await svc.rpc("check_tile_rate_limit", {
    p_ip_hash: hash,
    p_scope: scope,
    p_limit: limit,
  });
  if (error || !data || !Array.isArray(data) || data.length === 0) {
    return { ok: false };
  }
  const row = data[0] as {
    o_allowed?: boolean;
    o_count?: number;
    o_retry_after?: number;
  };
  if (typeof row.o_allowed !== "boolean") {
    return { ok: false };
  }
  return {
    ok: true,
    allowed: row.o_allowed,
    retryAfter: typeof row.o_retry_after === "number" ? row.o_retry_after : 0,
  };
}
