// Integration test: handler tile-token (tile-token/index.ts) dengan
// fetch stub (RPC Supabase diganti stub lokal — TIDAK ADA jaringan nyata).
// Dijalankan: deno test --allow-all supabase/functions/tile-proxy/
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { handleTileToken } from "../tile-token/index.ts";
import { verifyTileToken } from "../_shared/token.ts";
import {
  setupEnv,
  installFetchStub,
  stub,
  tileHeaders,
  TEST_TILE_SECRET,
  TEST_IP,
  TEST_IP_OTHER,
} from "./test_helpers.ts";

setupEnv();
installFetchStub();

function resetStubs(): void {
  stub.rpc = { mode: "allow" };
  stub.upstream = { mode: "ok" };
  stub.rpcCalls = 0;
}

async function postToken(ip: string = TEST_IP, referer = "https://app.test/peta"): Promise<Response> {
  return await handleTileToken(
    new Request("https://test.supabase.co/functions/v1/tile-token", {
      method: "POST",
      headers: { ...tileHeaders(ip), referer, "Content-Type": "application/json" },
      body: "{}",
    }),
  );
}

Deno.test("tile-token: POST valid -> 200 + token terverifikasi", async () => {
  resetStubs();
  const res = await postToken();
  assertEquals(res.status, 200);
  const body = await res.json() as { token: string; expires_at: number };
  assertEquals(typeof body.token, "string");
  assertEquals((await verifyTileToken(TEST_TILE_SECRET, body.token, TEST_IP)).ok, true);
  // Token TIDAK berlaku untuk IP lain.
  assertEquals((await verifyTileToken(TEST_TILE_SECRET, body.token, TEST_IP_OTHER)).ok, false);
});

Deno.test("tile-token: method bukan POST -> 405", async () => {
  resetStubs();
  const res = await handleTileToken(
    new Request("https://test.supabase.co/functions/v1/tile-token", {
      method: "GET",
      headers: tileHeaders(),
    }),
  );
  assertEquals(res.status, 405);
});

Deno.test("tile-token: Referer tidak diizinkan -> 403", async () => {
  resetStubs();
  const res = await postToken(TEST_IP, "https://evil.example/x");
  assertEquals(res.status, 403);
});

Deno.test("tile-token: penerbitan berulang melewati 10/menit/IP -> 429", async () => {
  resetStubs();
  stub.rpc = { mode: "count", limit: 10 };
  stub.rpcCalls = 0;
  const statuses: number[] = [];
  for (let i = 0; i < 11; i++) {
    statuses.push((await postToken()).status);
  }
  assertEquals(statuses.slice(0, 10), Array(10).fill(200));
  assertEquals(statuses[10], 429);
});

Deno.test("tile-token: RPC rate limit gagal -> 503 fail closed", async () => {
  resetStubs();
  stub.rpc = { mode: "error" };
  assertEquals((await postToken()).status, 503);
});

Deno.test("tile-token: TILE_TOKEN_SECRET belum diatur -> 500", async () => {
  resetStubs();
  Deno.env.delete("TILE_TOKEN_SECRET");
  try {
    assertEquals((await postToken()).status, 500);
  } finally {
    Deno.env.set("TILE_TOKEN_SECRET", TEST_TILE_SECRET);
  }
});
