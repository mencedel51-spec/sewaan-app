// Integration test: handler tile-proxy (index.ts) dengan fetch stub.
// Upstream CARTO dan RPC Supabase diganti stub lokal — TIDAK ADA
// jaringan nyata dalam test ini. Dijalankan:
//   deno test --allow-all supabase/functions/tile-proxy/
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import { handleTileProxy } from "./index.ts";
import { hmacHex, ipHash, TOKEN_AUDIENCE } from "../_shared/token.ts";
import {
  setupEnv,
  installFetchStub,
  stub,
  tileHeaders,
  tileUrl,
  validToken,
  PNG_1X1,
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

async function getTile(
  path = "/functions/v1/tile-proxy/voyager/16/123/456.png",
  token?: string,
  extraQuery = "",
  ip: string = TEST_IP,
  referer = "https://app.test/peta",
): Promise<Response> {
  return await handleTileProxy(
    new Request(tileUrl(path, token, extraQuery), {
      headers: { ...tileHeaders(ip), referer },
    }),
  );
}

Deno.test("handler: token valid -> 200 image/png berisi tile", async () => {
  resetStubs();
  const res = await getTile(undefined, await validToken());
  assertEquals(res.status, 200);
  assertEquals(res.headers.get("content-type"), "image/png");
  const body = new Uint8Array(await res.arrayBuffer());
  assertEquals(body.length, PNG_1X1.length);
});

Deno.test("handler: tanpa token -> 401", async () => {
  resetStubs();
  assertEquals((await getTile()).status, 401);
});

Deno.test("handler: token palsu (secret salah) -> 401", async () => {
  resetStubs();
  const { token } = await import("../_shared/token.ts").then((m) =>
    m.issueTileToken("TEST_ONLY_FAKE_WRONG_SECRET", TEST_IP)
  );
  assertEquals((await getTile(undefined, token)).status, 401);
});

Deno.test("handler: token kedaluwarsa -> 401", async () => {
  resetStubs();
  const pastExp = Math.floor(Date.now() / 1000) - 10;
  const hash = await ipHash(TEST_IP);
  const payload = `v1.${pastExp}.${TOKEN_AUDIENCE}.${hash}`;
  const sig = await hmacHex(TEST_TILE_SECRET, payload);
  assertEquals((await getTile(undefined, `${payload}.${sig}`)).status, 401);
});

Deno.test("handler: token dari IP berbeda -> 401", async () => {
  resetStubs();
  const token = await validToken(TEST_IP);
  assertEquals((await getTile(undefined, token, "", TEST_IP_OTHER)).status, 401);
});

Deno.test("handler: token audience lain -> 401", async () => {
  resetStubs();
  const exp = Math.floor(Date.now() / 1000) + 600;
  const hash = await ipHash(TEST_IP);
  const payload = `v1.${exp}.layanan-lain.${hash}`;
  const sig = await hmacHex(TEST_TILE_SECRET, payload);
  assertEquals((await getTile(undefined, `${payload}.${sig}`)).status, 401);
});

Deno.test("handler: z/x/y/style tidak valid -> 400", async () => {
  resetStubs();
  const token = await validToken();
  const cases = [
    "/functions/v1/tile-proxy/voyager/21/1/1.png",
    "/functions/v1/tile-proxy/voyager/1/2/1.png",
    "/functions/v1/tile-proxy/satellite/16/1/2.png",
    "/functions/v1/tile-proxy/voyager/16/1/2.jpg",
    "/functions/v1/tile-proxy/https://evil.example/16/1/2.png",
    "/functions/v1/tile-proxy/../voyager/16/1/2.png",
  ];
  for (const path of cases) {
    assertEquals((await getTile(path, token)).status, 400, path);
  }
});

Deno.test("handler: parameter query selain ?t= -> 400", async () => {
  resetStubs();
  const token = await validToken();
  const res = await getTile(undefined, token, "&host=evil.example");
  assertEquals(res.status, 400);
});

Deno.test("handler: Referer tidak diizinkan -> 403", async () => {
  resetStubs();
  const res = await getTile(undefined, await validToken(), "", TEST_IP, "https://evil.example/x");
  assertEquals(res.status, 403);
});

Deno.test("handler: rate limit terlampaui -> 429 + Retry-After", async () => {
  resetStubs();
  stub.rpc = { mode: "deny", retryAfter: 42 };
  const res = await getTile(undefined, await validToken());
  assertEquals(res.status, 429);
  assertEquals(res.headers.get("Retry-After"), "42");
});

Deno.test("handler: RPC rate limit gagal -> 503 fail closed", async () => {
  resetStubs();
  stub.rpc = { mode: "error" };
  const res = await getTile(undefined, await validToken());
  assertEquals(res.status, 503);
});

Deno.test("handler: upstream timeout -> 502", async () => {
  resetStubs();
  stub.upstream = { mode: "timeout" };
  assertEquals((await getTile(undefined, await validToken())).status, 502);
});

Deno.test("handler: upstream error 500 -> 502", async () => {
  resetStubs();
  stub.upstream = { mode: "error" };
  assertEquals((await getTile(undefined, await validToken())).status, 502);
});

Deno.test("handler: upstream content-type bukan image/png -> 502", async () => {
  resetStubs();
  stub.upstream = { mode: "wrong-type" };
  assertEquals((await getTile(undefined, await validToken())).status, 502);
});

Deno.test("handler: upstream melebihi 1 MB (declared) -> 502", async () => {
  resetStubs();
  stub.upstream = { mode: "oversize-declared" };
  assertEquals((await getTile(undefined, await validToken())).status, 502);
});

Deno.test("handler: upstream melebihi 1 MB (streaming) -> 502", async () => {
  resetStubs();
  stub.upstream = { mode: "oversize-stream" };
  assertEquals((await getTile(undefined, await validToken())).status, 502);
});

Deno.test("handler: TILE_TOKEN_SECRET belum diatur -> 500", async () => {
  resetStubs();
  Deno.env.delete("TILE_TOKEN_SECRET");
  try {
    assertEquals((await getTile(undefined, "v1.1.x.00")).status, 500);
  } finally {
    Deno.env.set("TILE_TOKEN_SECRET", TEST_TILE_SECRET);
  }
});

Deno.test("handler: method bukan GET -> 405", async () => {
  resetStubs();
  const res = await handleTileProxy(
    new Request(tileUrl(undefined, await validToken()), {
      method: "POST",
      headers: tileHeaders(),
    }),
  );
  assertEquals(res.status, 405);
});
