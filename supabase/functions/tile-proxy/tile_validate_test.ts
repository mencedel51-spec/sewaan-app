// Unit test: validasi path/query tile + clientIp (_shared/tile_validate.ts).
// Dijalankan: deno test --allow-all supabase/functions/tile-proxy/
import { assertEquals } from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  parseTilePath,
  parseTileQuery,
  maskIp,
  clientIp,
} from "../_shared/tile_validate.ts";

Deno.test("path tile valid (style eksplisit, default, retina)", () => {
  const a = parseTilePath("/functions/v1/tile-proxy/voyager/16/123/456.png");
  assertEquals(a.ok, true);
  if (a.ok) {
    assertEquals(a.value, { style: "voyager", z: 16, x: 123, y: 456, retina: false });
  }
  const b = parseTilePath("/functions/v1/tile-proxy/16/123/456.png");
  assertEquals(b.ok, true);
  if (b.ok) assertEquals(b.value.style, "voyager");
  const c = parseTilePath("/functions/v1/tile-proxy/dark_all/10/1/2@2x.png");
  assertEquals(c.ok, true);
  if (c.ok) assertEquals(c.value.retina, true);
});

Deno.test("URL absolut sebagai parameter ditolak", () => {
  // Host eksternal diselipkan sebagai segmen path.
  assertEquals(
    parseTilePath("/functions/v1/tile-proxy/https://evil.example/16/1/2.png").ok,
    false,
  );
  assertEquals(
    parseTilePath("/tile-proxy/voyager/16/123/https%3A%2F%2Fevil.example").ok,
    false,
  );
});

Deno.test("path tanpa segmen tile-proxy ditolak", () => {
  assertEquals(parseTilePath("/functions/v1/voyager/16/1/2.png").ok, false);
  assertEquals(parseTilePath("/voyager/16/1/2.png").ok, false);
});

Deno.test("path traversal ditolak", () => {
  assertEquals(parseTilePath("/tile-proxy/../voyager/16/1/2.png").ok, false);
  assertEquals(
    parseTilePath("/functions/v1/tile-proxy/voyager/16/%2e%2e/2.png").ok,
    false,
  );
  // URL yang sudah dinormalkan browser pun tetap harus lolos validasi
  // angka — traversal tidak pernah menghasilkan koordinat valid.
  const normalized = new URL(
    "https://x/functions/v1/tile-proxy/voyager/../../etc/passwd",
  ).pathname;
  assertEquals(parseTilePath(normalized).ok, false);
});

Deno.test("z di luar rentang ditolak", () => {
  assertEquals(parseTilePath("/tile-proxy/voyager/21/1/1.png").ok, false);
  assertEquals(parseTilePath("/tile-proxy/voyager/99/1/1.png").ok, false);
  assertEquals(parseTilePath("/tile-proxy/voyager/-1/1/1.png").ok, false);
  assertEquals(parseTilePath("/tile-proxy/voyager/abc/1/1.png").ok, false);
});

Deno.test("x/y di luar rentang zoom ditolak", () => {
  assertEquals(parseTilePath("/tile-proxy/voyager/1/2/1.png").ok, false); // z=1 max 1
  assertEquals(parseTilePath("/tile-proxy/voyager/1/1/2.png").ok, false);
  assertEquals(parseTilePath("/tile-proxy/voyager/0/1/0.png").ok, false); // z=0 max 0
  assertEquals(parseTilePath("/tile-proxy/voyager/0/0/0.png").ok, true);
});

Deno.test("style tidak dikenal dan suffix salah ditolak", () => {
  assertEquals(parseTilePath("/tile-proxy/satellite/16/1/2.png").ok, false);
  assertEquals(parseTilePath("/tile-proxy/voyager/16/1/2.jpg").ok, false);
  assertEquals(parseTilePath("/tile-proxy/voyager/16/1/2.png/extra").ok, false);
  assertEquals(parseTilePath("/tile-proxy/voyager/16/1/2@3x.png").ok, false);
});

Deno.test("query hanya ?t= yang dibaca; parameter lain ditolak", () => {
  const only = parseTileQuery(new URLSearchParams("t=abc.def"));
  assertEquals(only.ok, true);
  if (only.ok) assertEquals(only.token, "abc.def");
  assertEquals(parseTileQuery(new URLSearchParams("")).ok, true);
  assertEquals(
    parseTileQuery(new URLSearchParams("t=abc&host=evil.example")).ok,
    false,
  );
  assertEquals(parseTileQuery(new URLSearchParams("url=https://evil.example")).ok, false);
});

Deno.test("maskIp menyamarkan IPv4/IPv6", () => {
  assertEquals(maskIp("203.0.113.7"), "203.0.*.*");
  assertEquals(maskIp("2001:db8:85a3:1:2:3:4:5").startsWith("2001:db8:85a3:"), true);
  assertEquals(maskIp("bukan-ip"), "unknown");
});

Deno.test("clientIp memakai entri TERAKHIR x-forwarded-for (anti-spoof)", () => {
  const req = new Request("https://x/", {
    headers: { "x-forwarded-for": "1.2.3.4, 203.0.113.7" },
  });
  // Entri pertama (klaim client, bisa palsu) diabaikan; entri terakhir
  // (ditambahkan edge tepercaya) yang dipakai.
  assertEquals(clientIp(req), "203.0.113.7");
  const single = new Request("https://x/", {
    headers: { "x-forwarded-for": "203.0.113.7" },
  });
  assertEquals(clientIp(single), "203.0.113.7");
  assertEquals(clientIp(new Request("https://x/")), "unknown");
});
