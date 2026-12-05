// Unit test: helper token HMAC (_shared/token.ts).
// Dijalankan: deno test --allow-all supabase/functions/tile-proxy/
// Secret di sini PALSU dan jelas hanya untuk pengujian lokal.
import { assertEquals, assertNotEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  issueTileToken,
  verifyTileToken,
  hmacHex,
  hmacVerify,
  ipHash,
  sha256Hex,
  constantTimeEqual,
  TOKEN_AUDIENCE,
  TOKEN_TTL_SECONDS,
} from "../_shared/token.ts";

const SECRET = "TEST_ONLY_FAKE_TILE_TOKEN_SECRET";
const WRONG_SECRET = "TEST_ONLY_FAKE_WRONG_SECRET";
const IP = "203.0.113.7";
const IP_OTHER = "198.51.100.23";

Deno.test("token valid diterbitkan lalu terverifikasi", async () => {
  const { token, expiresAt } = await issueTileToken(SECRET, IP);
  assertEquals((await verifyTileToken(SECRET, token, IP)).ok, true);
  const now = Math.floor(Date.now() / 1000);
  assertEquals(expiresAt - now <= TOKEN_TTL_SECONDS, true);
  assertEquals(expiresAt - now > TOKEN_TTL_SECONDS - 5, true);
  assertEquals(token.split(".")[2], TOKEN_AUDIENCE);
});

Deno.test("token palsu (secret salah) ditolak signature", async () => {
  const { token } = await issueTileToken(SECRET, IP);
  assertEquals(await verifyTileToken(WRONG_SECRET, token, IP), {
    ok: false,
    reason: "signature",
  });
});

Deno.test("token yang payload-nya dimodifikasi ditolak signature", async () => {
  const { token } = await issueTileToken(SECRET, IP);
  const parts = token.split(".");
  // Ubah satu digit exp (payload berubah, signature tidak cocok lagi).
  const expMod = String(Number(parts[1]) + 60);
  const tampered = [parts[0], expMod, parts[2], parts[3], parts[4]].join(".");
  assertEquals(await verifyTileToken(SECRET, tampered, IP), {
    ok: false,
    reason: "signature",
  });
});

Deno.test("token kedaluwarsa ditolak expired", async () => {
  const pastExp = Math.floor(Date.now() / 1000) - 10;
  const hash = await ipHash(IP);
  const payload = `v1.${pastExp}.${TOKEN_AUDIENCE}.${hash}`;
  const sig = await hmacHex(SECRET, payload);
  assertEquals(await verifyTileToken(SECRET, `${payload}.${sig}`, IP), {
    ok: false,
    reason: "expired",
  });
});

Deno.test("token dipakai dari IP berbeda ditolak ip", async () => {
  const { token } = await issueTileToken(SECRET, IP);
  assertEquals(await verifyTileToken(SECRET, token, IP_OTHER), {
    ok: false,
    reason: "ip",
  });
});

Deno.test("token audience lain ditolak audience", async () => {
  const exp = Math.floor(Date.now() / 1000) + 600;
  const hash = await ipHash(IP);
  const payload = `v1.${exp}.layanan-lain.${hash}`;
  const sig = await hmacHex(SECRET, payload);
  assertEquals(await verifyTileToken(SECRET, `${payload}.${sig}`, IP), {
    ok: false,
    reason: "audience",
  });
});

Deno.test("token format rusak ditolak format", async () => {
  for (const bad of [
    "",
    "v1.123",
    "v1.abc.sewaan-tile.0123456789abcdef.00",
    "v2.9999999999.sewaan-tile.0123456789abcdef." + "0".repeat(64),
    "v1.9999999999.sewaan-tile.zzzzzzzzzzzzzzzz." + "0".repeat(64),
    "v1.9999999999.sewaan-tile.0123456789abcdef." + "zz".repeat(32),
  ]) {
    assertEquals(await verifyTileToken(SECRET, bad, IP), {
      ok: false,
      reason: "format",
    });
  }
});

Deno.test("hmacVerify timing-safe: benar lolos, salah ditolak", async () => {
  const msg = "v1.123.sewaan-tile.0123456789abcdef";
  const sig = await hmacHex(SECRET, msg);
  assertEquals(await hmacVerify(SECRET, msg, sig), true);
  const wrongSig = sig.slice(0, 63) + (sig[63] === "0" ? "1" : "0");
  assertEquals(await hmacVerify(SECRET, msg, wrongSig), false);
  assertEquals(await hmacVerify(WRONG_SECRET, msg, sig), false);
});

Deno.test("ipHash deterministik dan berbeda antar IP", async () => {
  assertEquals(await ipHash(IP), await ipHash(IP));
  assertNotEquals(await ipHash(IP), await ipHash(IP_OTHER));
  assertEquals((await ipHash(IP)).length, 16);
  assertEquals((await sha256Hex("x")).length, 64);
});

Deno.test("constantTimeEqual membandingkan benar", () => {
  assertEquals(constantTimeEqual("abc", "abc"), true);
  assertEquals(constantTimeEqual("abc", "abd"), false);
  assertEquals(constantTimeEqual("abc", "abcd"), false);
});
