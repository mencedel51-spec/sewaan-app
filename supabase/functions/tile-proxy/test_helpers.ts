// Helper bersama untuk Deno.test tile-proxy / tile-token.
// BUKAN file test (tidak bernama *_test.ts) — hanya dipakai test.
// Semua secret di sini adalah nilai PALSU yang jelas-jelas hanya untuk
// pengujian lokal ("TEST_ONLY_FAKE_..."), BUKAN kredensial asli.

import { issueTileToken } from "../_shared/token.ts";

export const TEST_TILE_SECRET = "TEST_ONLY_FAKE_TILE_TOKEN_SECRET";
export const TEST_CARTO_KEY = "TEST_ONLY_FAKE_CARTO_KEY";
export const TEST_IP = "203.0.113.7"; // TEST-NET-3 (dokumentasi saja)
export const TEST_IP_OTHER = "198.51.100.23"; // TEST-NET-2 (dokumentasi saja)

export function setupEnv(): void {
  Deno.env.set("TILE_TOKEN_SECRET", TEST_TILE_SECRET);
  Deno.env.set("CARTO_API_KEY", TEST_CARTO_KEY);
  Deno.env.set("CARTO_ALLOWED_REFERERS", "app.test");
  Deno.env.set("SUPABASE_URL", "https://test.supabase.co");
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "TEST_ONLY_FAKE_SERVICE_ROLE_KEY");
}

export function tileHeaders(ip: string = TEST_IP): Record<string, string> {
  return {
    "x-forwarded-for": ip,
    "referer": "https://app.test/peta",
  };
}

/** PNG 1x1 transparan (70 byte) sebagai tile upstream palsu. */
export const PNG_1X1 = Uint8Array.from(
  atob(
    "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==",
  ),
  (c) => c.charCodeAt(0),
);

export type RpcBehavior =
  | { mode: "allow" }
  | { mode: "deny"; retryAfter: number }
  | { mode: "error" }
  | { mode: "count"; limit: number };

export type UpstreamBehavior =
  | { mode: "ok" }
  | { mode: "error" }
  | { mode: "wrong-type" }
  | { mode: "oversize-declared" }
  | { mode: "oversize-stream" }
  | { mode: "timeout" };

export const stub = {
  rpc: { mode: "allow" } as RpcBehavior,
  upstream: { mode: "ok" } as UpstreamBehavior,
  rpcCalls: 0,
};

const origFetch = globalThis.fetch;

export function installFetchStub(): void {
  globalThis.fetch = (async (
    input: string | URL | Request,
    _init?: unknown,
  ) => {
    const url = String(input instanceof Request ? input.url : input);
    if (url.includes("/rest/v1/rpc/check_tile_rate_limit")) {
      stub.rpcCalls += 1;
      if (stub.rpc.mode === "error") {
        return new Response(JSON.stringify({ message: "db down (stub)" }), {
          status: 500,
          headers: { "Content-Type": "application/json" },
        });
      }
      if (stub.rpc.mode === "deny") {
        return new Response(
          JSON.stringify([{
            o_allowed: false,
            o_count: 301,
            o_retry_after: stub.rpc.retryAfter,
          }]),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      if (stub.rpc.mode === "count") {
        const allowed = stub.rpcCalls <= stub.rpc.limit;
        return new Response(
          JSON.stringify([{
            o_allowed: allowed,
            o_count: stub.rpcCalls,
            o_retry_after: allowed ? 0 : 37,
          }]),
          { status: 200, headers: { "Content-Type": "application/json" } },
        );
      }
      return new Response(
        JSON.stringify([{ o_allowed: true, o_count: 1, o_retry_after: 0 }]),
        { status: 200, headers: { "Content-Type": "application/json" } },
      );
    }
    if (url.startsWith("https://basemaps.cartocdn.com/")) {
      switch (stub.upstream.mode) {
        case "error":
          return new Response("upstream error (stub)", {
            status: 500,
            headers: { "Content-Type": "text/html" },
          });
        case "wrong-type":
          return new Response(PNG_1X1, {
            status: 200,
            headers: { "Content-Type": "image/jpeg" },
          });
        case "oversize-declared":
          return new Response(PNG_1X1, {
            status: 200,
            headers: {
              "Content-Type": "image/png",
              "Content-Length": "1000001",
            },
          });
        case "oversize-stream": {
          const big = new Uint8Array(1_000_001).fill(0x89);
          return new Response(big, {
            status: 200,
            headers: { "Content-Type": "image/png" },
          });
        }
        case "timeout":
          throw new DOMException("The operation timed out.", "TimeoutError");
        case "ok":
        default:
          return new Response(PNG_1X1, {
            status: 200,
            headers: {
              "Content-Type": "image/png",
              "Content-Length": String(PNG_1X1.byteLength),
            },
          });
      }
    }
    throw new Error("fetch tak terduga dalam test: " + url);
  }) as typeof fetch;
}

export function restoreFetch(): void {
  globalThis.fetch = origFetch;
}

export async function validToken(ip: string = TEST_IP): Promise<string> {
  const { token } = await issueTileToken(TEST_TILE_SECRET, ip);
  return token;
}

export function tileUrl(
  path = "/functions/v1/tile-proxy/voyager/16/123/456.png",
  token?: string,
  extraQuery = "",
): string {
  const q = token ? `?t=${token}${extraQuery}` : extraQuery ? `?${extraQuery.slice(1)}` : "";
  return `https://test.supabase.co${path}${q}`;
}
