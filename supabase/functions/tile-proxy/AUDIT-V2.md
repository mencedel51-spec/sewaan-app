# AUDIT v2 — Proxy Tile CARTO (tile-proxy + tile-token)

**Tanggal:** 5 Des 2026 (WIB)
**Lingkup:** `supabase/functions/tile-proxy/`, `supabase/functions/tile-token/`,
`supabase/functions/_shared/token.ts`, `tile_validate.ts`, `rate_limit.ts`,
`supabase/migrations/0007_tile_rate_limits.sql`
**Status deploy:** BELUM DI-DEPLOY (K-1 proyek Supabase belum ada, secret
belum dikonfigurasi). Semua bukti di bawah ini adalah pengujian LOKAL.

> **PERNYATAAN TEGAS:** Proxy ini **TIDAK** dinyatakan aman atau siap
> produksi. Pengujian lokal di bawah membuktikan perilaku kode terhadap
> stub, BUKAN perilaku terhadap Supabase Cloud, CARTO asli, atau browser
> nyata. Kasus yang membutuhkan deployment ditandai **BELUM DIUJI** dan
> TIDAK BOLEH diubah menjadi LULUS tanpa bukti pengujian aktual
> (lihat §6 dan §7).

## Ringkasan verdict 11 kasus

| # | Kasus | Verdict | Bukti |
|---|---|---|---|
| 1 | Token valid | LULUS (lokal) | Unit test + handler test 200 |
| 2 | Token palsu | LULUS (lokal) | Unit test + handler test 401 |
| 3 | Token kedaluwarsa | LULUS (lokal) | Unit test + handler test 401 |
| 4 | IP berbeda | LULUS (lokal) | Unit test + handler test 401 |
| 5 | Rate limit terlampaui | LULUS (lokal, jalur 429) | Handler test 429 + Retry-After |
| 6 | Database rate limit tidak tersedia | LULUS (lokal, fail closed) | Handler test 503 |
| 7 | URL eksternal dan path traversal | LULUS (lokal) | Unit test + handler test 400 |
| 8 | Style tidak diizinkan | LULUS (lokal) | Unit test + handler test 400 |
| 9 | CARTO timeout dan respons error | LULUS (lokal, stub) | Handler test 502 |
| 10 | Percobaan penerbitan token berulang | LULUS (lokal, stub) | 10×200 lalu 429 |
| 11 | Pengujian tile melalui browser nyata | **BELUM DIUJI** | Butuh deployment + browser nyata |

"LULUS (lokal)" berarti: perilaku kode TERBUKTI terhadap stub lokal
(RPC Supabase dan upstream CARTO diganti stub di `test_helpers.ts`).
Perilaku terhadap Postgres asli, CARTO asli, dan browser nyata
BELUM DIUJI (lihat §6).

---

## 1. Token valid

**Verdict: LULUS (lokal).**

- Unit test `token_test.ts` — "token valid diterbitkan lalu
  terverifikasi": `issueTileToken` → `verifyTileToken` mengembalikan
  `{ ok: true }`; `expires_at` berada dalam 600 detik ke depan;
  audience token adalah `sewaan-tile`.
- Handler test `tile_proxy_test.ts` — "handler: token valid -> 200
  image/png berisi tile": token valid + Referer diizinkan + RPC stub
  allow + upstream stub PNG → status **200**, `Content-Type:
  image/png`, body 70 byte sama persis dengan PNG stub.
- Handler test `tile_token_test.ts` — "tile-token: POST valid -> 200 +
  token terverifikasi": `POST /tile-token` → 200 dengan `token` dan
  `expires_at`; token hasil terverifikasi untuk IP peminta dan
  DITOLAK untuk IP lain.

## 2. Token palsu

**Verdict: LULUS (lokal).**

- Unit test "token palsu (secret salah) ditolak signature":
  token ditandatangani secret benar, diverifikasi secret salah →
  `{ ok: false, reason: "signature" }`.
- Unit test "token yang payload-nya dimodifikasi ditolak signature":
  satu digit `exp` diubah → signature tidak cocok → `signature`.
- Unit test "hmacVerify timing-safe: benar lolos, salah ditolak":
  signature benar lolos `crypto.subtle.verify`; satu karakter diubah
  atau secret salah → `false`.
- Handler test "handler: token palsu (secret salah) -> 401" dan
  "handler: token audience lain -> 401": keduanya dijawab **401**
  tanpa rincian alasan ke client.

## 3. Token kedaluwarsa

**Verdict: LULUS (lokal).**

- Unit test "token kedaluwarsa ditolak expired": token yang
  ditandatangani dengan `exp` 10 detik di masa lalu → `{ ok: false,
  reason: "expired" }`.
- Handler test "handler: token kedaluwarsa -> 401": **401**.

## 4. IP berbeda

**Verdict: LULUS (lokal).**

- Unit test "token dipakai dari IP berbeda ditolak ip": token untuk
  `203.0.113.7` diverifikasi dari `198.51.100.23` → `{ ok: false,
  reason: "ip" }`.
- Handler test "handler: token dari IP berbeda -> 401": **401**.
- Unit test `tile_validate_test.ts` — "clientIp memakai entri
  TERAKHIR x-forwarded-for (anti-spoof)": header
  `1.2.3.4, 203.0.113.7` → IP yang dipakai `203.0.113.7`
  (entri pertama yang bisa dipalsukan client diabaikan).

## 5. Rate limit terlampaui

**Verdict: LULUS (lokal, jalur 429) — perilaku terhadap Postgres asli BELUM DIUJI.**

- Handler test "handler: rate limit terlampaui -> 429 +
  Retry-After": RPC stub mengembalikan `o_allowed=false,
  o_retry_after=42` → tile-proxy menjawab **429** dengan header
  `Retry-After: 42`.
- Handler test "tile-token: penerbitan berulang melewati 10/menit/IP
  -> 429": RPC stub mode `count` (batas 10) — 10 POST pertama → 200,
  POST ke-11 → **429**.
- **Yang BELUM DIUJI:** apakah UPSERT atomik di
  `check_tile_rate_limit` benar-benar menahan permintaan bersamaan di
  Postgres asli, dan apakah batas 300/menit/IP (tile) dan
  10/menit/IP (token) terhitung benar terhadap database nyata.
  Migrasi 0007 belum pernah dijalankan (tidak ada database Supabase;
  mesin ini tanpa `psql`). Lihat §6.

## 6. Database rate limit tidak tersedia (fail closed)

**Verdict: LULUS (lokal, fail closed) — perilaku saat DB Cloud down BELUM DIUJI.**

- Handler test "handler: RPC rate limit gagal -> 503 fail closed"
  (tile-proxy) dan "tile-token: RPC rate limit gagal -> 503 fail
  closed" (tile-token): RPC stub mengembalikan HTTP 500 → kedua
  fungsi menjawab **503** ("Layanan sementara tidak tersedia"),
  TIDAK lolos tanpa rate limit.
- **Yang BELUM DIUJI:** fail closed terhadap database Supabase Cloud
  yang benar-benar tidak terjangkau (butuh deployment + DB nyata).

## 7. URL eksternal dan path traversal

**Verdict: LULUS (lokal).**

- Unit test "URL absolut sebagai parameter ditolak": path berisi
  `https://evil.example` sebagai segmen → `ok: false`.
- Unit test "path traversal ditolak": `/tile-proxy/../voyager/...`,
  `%2e%2e`, dan path hasil normalisasi `new URL()` → `ok: false`.
- Unit test "path tanpa segmen tile-proxy ditolak": path yang tidak
  mengandung `tile-proxy` → `ok: false`.
- Handler test "handler: z/x/y/style tidak valid -> 400": enam path
  (termasuk URL absolut dan traversal) semuanya dijawab **400**.
- Handler test "handler: parameter query selain ?t= -> 400":
  `?t=<token>&host=evil.example` → **400** (tidak ada passthrough
  query ke upstream).
- **Temuan saat pengujian (diperbaiki):** putaran test pertama
  menemukan cacat nyata — path hasil normalisasi URL
  (`/tile-proxy/../voyager/...` → `/voyager/...`) LOLOS karena
  fallback `segments.slice(-4)` menerima path tanpa segmen
  `tile-proxy`. Fallback itu DIHAPUS (`tile_validate.ts`,
  `parseTilePath` kini menolak bila segmen `tile-proxy` tidak ada);
  test ulang: 44/44 lolos. Lihat §8 riwayat putaran test.

## 8. Style tidak diizinkan

**Verdict: LULUS (lokal).**

- Unit test "style tidak dikenal dan suffix salah ditolak":
  `satellite`, suffix `.jpg`, `@3x.png`, segmen ekstra → `ok: false`.
- Unit test "z di luar rentang ditolak": z 21, 99, -1, `abc` → `ok: false`.
- Unit test "x/y di luar rentang zoom ditolak": z=1 x=2, z=1 y=2,
  z=0 x=1 → `ok: false`; z=0 x=0 y=0 → `ok: true`.
- Handler test "handler: z/x/y/style tidak valid -> 400" (lihat §7).

## 9. CARTO timeout dan respons error

**Verdict: LULUS (lokal, stub upstream) — perilaku terhadap CARTO asli BELUM DIUJI.**

- Handler test "handler: upstream timeout -> 502": stub melempar
  `TimeoutError` (simulasi `AbortSignal.timeout` 10 detik) → **502**.
- Handler test "handler: upstream error 500 -> 502": upstream 500 → **502**.
- Handler test "handler: upstream content-type bukan image/png ->
  502": upstream 200 `image/jpeg` → **502** (hanya `image/png`
  diteruskan).
- Handler test "handler: upstream melebihi 1 MB (declared) -> 502"
  dan "(streaming) -> 502": `Content-Length: 1000001` dan body
  streaming 1.000.001 byte tanpa `Content-Length` → keduanya **502**.
- **Yang BELUM DIUJI:** timeout/error/ukuran respons terhadap
  `basemaps.cartocdn.com` asli (butuh deployment + kunci CARTO asli).

## 10. Percobaan penerbitan token berulang

**Verdict: LULUS (lokal, stub) — penghitungan terhadap DB nyata BELUM DIUJI.**

- Handler test "tile-token: penerbitan berulang melewati 10/menit/IP
  -> 429" (lihat §5): 10 penerbitan → 200, ke-11 → 429.
- Batas penerbitan token (10/menit/IP) TERPISAH dan lebih ketat dari
  batas tile (300/menit/IP) — `tile-token/index.ts:45`
  (`TOKEN_RATE_MAX = 10`) vs `tile-proxy/index.ts:73`
  (`TILE_RATE_MAX = 300`).
- **Yang BELUM DIUJI:** penghitungan 10/menit/IP terhadap tabel
  `tile_rate_limits` nyata (butuh deployment + migrasi 0007 jalan).

## 11. Pengujian tile melalui browser nyata

**Verdict: BELUM DIUJI.**

- Alasan: membutuhkan (a) proyek Supabase (K-1) yang belum ada,
  (b) Secret `CARTO_API_KEY` (baru, setelah rotasi) dan
  `TILE_TOKEN_SECRET` yang belum dikonfigurasi, (c) deployment kedua
  fungsi, dan (d) browser nyata — subagen ini tidak dapat memakai
  browser live. Tidak ada tile yang pernah diminta ke CARTO asli dari
  kode ini.
- Yang harus diuji setelah deployment (rencana, belum dijalankan):
  token diambil lewat `POST /tile-token` dari browser; tile tampil di
  Leaflet (peta Voyager, marker, atribusi); token kedaluwarsa membuat
  tile 401 lalu pulih setelah token baru; banjir request dari satu IP
  diamati 429 yang sebenarnya; pemeriksaan log Cloud (tidak ada
  kunci/token); fallback alamat + koordinat manual saat proxy mati.

---

## `deno check` (aktual)

Deno yang dipakai: `/home/hatch/.deno/bin/deno`
`deno 2.9.8 (stable, release, x86_64-unknown-linux-gnu)`, v8
15.0.245.2-rusty, typescript 6.0.3.

Perintah (dijalankan di `sewaan-app`, keadaan akhir kode):

```text
$ /home/hatch/.deno/bin/deno check supabase/functions/tile-proxy/index.ts supabase/functions/tile-token/index.ts
Check supabase/functions/tile-proxy/index.ts
Check supabase/functions/tile-token/index.ts
exit=0
```

Pemeriksaan yang sama juga dijalankan untuk modul bersama
(`_shared/token.ts`, `tile_validate.ts`, `rate_limit.ts`):
tiga baris `Check ...`, exit 0.

## `deno test` (aktual)

Perintah (dijalankan di `sewaan-app`):

```text
$ /home/hatch/.deno/bin/deno test --allow-all supabase/functions/tile-proxy/
ok | 44 passed | 0 failed (459ms)
```

**44 test, 44 lolos, 0 gagal** (putaran akhir). Upstream CARTO dan
RPC Supabase diganti stub lokal di `test_helpers.ts` — TIDAK ADA
jaringan nyata dalam test ini (satu-satunya download adalah modul
`deno.land/std` untuk assert dan dependensi `esm.sh` supabase-js
yang sudah ter-cache saat `deno check`).

### Daftar test (44)

**`token_test.ts` (10)** — token valid diterbitkan lalu
terverifikasi; token palsu (secret salah) ditolak signature; token
yang payload-nya dimodifikasi ditolak signature; token kedaluwarsa
ditolak expired; token dipakai dari IP berbeda ditolak ip; token
audience lain ditolak audience; token format rusak ditolak format;
hmacVerify timing-safe: benar lolos, salah ditolak; ipHash
deterministik dan berbeda antar IP; constantTimeEqual membandingkan
benar.

**`tile_validate_test.ts` (10)** — path tile valid (style eksplisit,
default, retina); URL absolut sebagai parameter ditolak; path
traversal ditolak; path tanpa segmen tile-proxy ditolak; z di luar
rentang ditolak; x/y di luar rentang zoom ditolak; style tidak
dikenal dan suffix salah ditolak; query hanya ?t= yang dibaca;
parameter lain ditolak; maskIp menyamarkan IPv4/IPv6; clientIp
memakai entri TERAKHIR x-forwarded-for (anti-spoof).

**`tile_proxy_test.ts` (18)** — handler: token valid -> 200
image/png berisi tile; handler: tanpa token -> 401; handler: token
palsu (secret salah) -> 401; handler: token kedaluwarsa -> 401;
handler: token dari IP berbeda -> 401; handler: token audience lain
-> 401; handler: z/x/y/style tidak valid -> 400; handler: parameter
query selain ?t= -> 400; handler: Referer tidak diizinkan -> 403;
handler: rate limit terlampaui -> 429 + Retry-After; handler: RPC
rate limit gagal -> 503 fail closed; handler: upstream timeout ->
502; handler: upstream error 500 -> 502; handler: upstream
content-type bukan image/png -> 502; handler: upstream melebihi 1 MB
(declared) -> 502; handler: upstream melebihi 1 MB (streaming) ->
502; handler: TILE_TOKEN_SECRET belum diatur -> 500; handler: method
bukan GET -> 405.

**`tile_token_test.ts` (6)** — tile-token: POST valid -> 200 +
token terverifikasi; tile-token: method bukan POST -> 405;
tile-token: Referer tidak diizinkan -> 403; tile-token: penerbitan
berulang melewati 10/menit/IP -> 429; tile-token: RPC rate limit
gagal -> 503 fail closed; tile-token: TILE_TOKEN_SECRET belum diatur
-> 500.

### Riwayat putaran test (jujur)

1. Putaran 1 — GAGAL type-check: `Uint8Array<ArrayBufferLike>`
   tidak dapat dipakai sebagai `BodyInit` di `new Response`
   (Deno 2.9 / TS 6.0.3). Diperbaiki: `readUpstreamCapped`
   mengembalikan `Uint8Array<ArrayBuffer>`.
2. Putaran 2 — 32 lolos, 11 gagal: cacat pada TEST (bukan kode
   produksi) — `restoreFetch()` dipanggil di scope modul sehingga
   stub fetch dicabut sebelum test jalan; RPC menembak host
   `test.supabase.co` asli dan gagal. Diperbaiki: hapus pemanggilan
   `restoreFetch()` di scope modul.
3. Putaran 3 — 42 lolos, 1 gagal: cacat NYATA pada kode produksi —
   fallback `segments.slice(-4)` di `parseTilePath` menerima path
   hasil normalisasi traversal tanpa segmen `tile-proxy` (kasus §7).
   Diperbaiki: tolak bila segmen `tile-proxy` tidak ada.
4. Putaran 4 (akhir) — **44 lolos, 0 gagal.**

---

## Pemeriksaan kebocoran secret (grep, aktual)

Perintah (dijalankan di `supabase/`):

```text
$ grep -rn "cb1_\|TEST_ONLY_FAKE" functions/tile-proxy functions/tile-token functions/_shared migrations/0007_tile_rate_limits.sql | grep -v "TEST_ONLY_FAKE" | wc -l
0
$ grep -rln "TEST_ONLY_FAKE" functions/
functions/tile-proxy/test_helpers.ts
functions/tile-proxy/token_test.ts
functions/tile-proxy/tile_proxy_test.ts
$ grep -rn "CARTO_API_KEY=\|TILE_TOKEN_SECRET=" functions/ migrations/ | grep -v "Deno.env.get"
functions/tile-proxy/README.md:26:supabase secrets set CARTO_API_KEY=YOUR_CARTO_API_KEY
functions/tile-proxy/README.md:121:  `supabase secrets set CARTO_API_KEY=<kunci-baru>`
$ grep -rni "riki@\|@gmail\|sewan\|neglasari\|tangerang" functions/tile-proxy functions/tile-token functions/_shared migrations/0007_tile_rate_limits.sql | wc -l
0
$ grep -rni "api[_-]key['\"]\s*[:=]\s*['\"][a-z0-9]" functions/tile-proxy functions/tile-token functions/_shared | wc -l
0
```

Hasil:

- **0 nilai kunci/token asli** di semua file yang dibuat/diubah
  (tidak ada pola `cb1_`, tidak ada nilai setelah `CARTO_API_KEY=` /
  `TILE_TOKEN_SECRET=` selain placeholder dokumentasi).
- 2 hit `CARTO_API_KEY=` keduanya adalah **placeholder dokumentasi**
  di README (`YOUR_CARTO_API_KEY` dan `<kunci-baru>`), bukan nilai.
- Nilai `TEST_ONLY_FAKE_*` hanya ada di 3 file test — nilai palsu
  yang jelas-jelas hanya untuk pengujian lokal, bukan kredensial.
- **0 data persona** (nama/email/alamat pemilik) di file-file tile
  dan migrasi 0007.
- **Audit log:** `console.error` hanya menyebut NAMA secret yang
  belum diatur (`"Secret TILE_TOKEN_SECRET belum diatur"`,
  `"Secret CARTO_API_KEY belum diatur"`) — nama, bukan nilai.
  `logTile` hanya mencatat `style, z, x, y, status, ip` yang
  disamarkan; log `tile-token` hanya `fn, status, ip` yang
  disamarkan. Token lengkap, kunci, dan secret TIDAK PERNAH
  ditulis ke log.
- **Kunci CARTO lama yang terekspos TIDAK dikembalikan di mana pun**
  dalam pekerjaan ini (nilainya tidak pernah ditulis ulang).
- **Data persona di 27 layar prototipe:** menurut laporan builder
  prototipe, penghapusan sudah dikerjakan (grep 0 kemunculan) —
  dicatat di sini sebagai bukti tingkat source dari builder
  tersebut, BUKAN hasil kerja fungsi ini dan BUKAN diverifikasi
  ulang di sini.

---

## Potongan kode yang relevan (agar bisa diperiksa)

### Token: penerbitan — `_shared/token.ts:117-127` (`issueTileToken`)

```ts
export async function issueTileToken(
  secret: string,
  ip: string,
): Promise<{ token: string; expiresAt: number }> {
  const expiresAt = Math.floor(Date.now() / 1000) + TOKEN_TTL_SECONDS; // 600 (baris 29)
  const hash = await ipHash(ip);
  const payload = `${TOKEN_VERSION}.${expiresAt}.${TOKEN_AUDIENCE}.${hash}`; // aud "sewaan-tile" (baris 30)
  const sig = await hmacHex(secret, payload);
  return { token: `${payload}.${sig}`, expiresAt };
}
```

### Token: verifikasi timing-safe — `_shared/token.ts:86-101` (`hmacVerify`) dan `:136-171` (`verifyTileToken`)

```ts
export async function hmacVerify(
  secret: string,
  message: string,
  sigHex: string,
): Promise<boolean> {
  const key = await crypto.subtle.importKey(
    "raw", new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" }, false, ["verify"],
  );
  return await crypto.subtle.verify(
    "HMAC", key, hexToBytes(sigHex) as BufferSource,
    new TextEncoder().encode(message),
  );
}
```

`verifyTileToken` memeriksa berurutan: format 5 segmen → `exp`
belum lewat → `aud` sama dengan `TOKEN_AUDIENCE` (perbandingan
constant-time) → `ip_hash` cocok dengan IP peminta (constant-time)
→ signature lewat `hmacVerify` (timing-safe di Web Crypto).
Alasan gagal: `format | expired | audience | ip | signature`.

### Validasi path (bukan open proxy) — `_shared/tile_validate.ts:35-84` (`parseTilePath`)

Menolak bila segmen `tile-proxy` tidak ada; style harus ada di
`TILE_STYLES` (`voyager`, `light_all`, `dark_all`); `z`/`x` harus
`^\d+$`; `y` harus `^(\d+)(@2x)?\.png$`; z 0–20; x/y dalam
0..2^z−1. Query hanya `?t=` (`parseTileQuery`, baris 93–106) —
parameter lain ditolak, tidak ada passthrough.

### IP (anti-spoof, defense-in-depth) — `_shared/tile_validate.ts:133-148` (`clientIp`)

Memakai entri **terakhir** `x-forwarded-for` (ditambahkan edge
tepercaya), bukan entri pertama yang bisa dipalsukan client.
Dokumentasi batasan ada di komentar fungsi: IP BUKAN identitas
(NAT/CGNAT, rantai proxy hulu) — ikatan IP hanya defense-in-depth.

### Rate limiting — `_shared/rate_limit.ts:19-55` (`checkRateLimit`) dan migrasi 0007

```ts
export async function checkRateLimit(
  ip: string, scope: RateLimitScope, limit: number,
): Promise<RateLimitResult> {
  // ...
  const { data, error } = await svc.rpc("check_tile_rate_limit", {
    p_ip_hash: hash, p_scope: scope, p_limit: limit,
  });
  if (error || !data || !Array.isArray(data) || data.length === 0) {
    return { ok: false }; // -> pemanggil menjawab 503 (fail closed)
  }
  // ...
}
```

Migrasi `0007_tile_rate_limits.sql`:

- Tabel `tile_rate_limits` (baris 34): `ip_hash` (SHA-256 hex, bukan
  IP mentah), `scope` (`tile`/`token`), `window_start`, `request_count`;
  PK gabungan; RLS aktif tanpa policy (hanya service role).
- Fungsi `check_tile_rate_limit` (baris 52): UPSERT atomik
  `on conflict (...) do update set request_count = ... + 1`
  (baris 72) dalam satu pernyataan; mengembalikan
  `allowed / count / retry_after`.
- `revoke execute ... from public; grant execute ... to service_role`
  (baris 98–99): RPC tidak bisa dipanggil anon langsung.
- Pembersihan oportunistik (peluang 2% per panggilan menghapus
  jendela > 1 jam) — `pg_cron` BELUM terverifikasi di Supabase Free.

### Gerbang handler tile-proxy — `tile-proxy/index.ts`

- Token dicek SEBELUM validasi parameter dan SEBELUM ke CARTO
  (baris 210–227): `parseTileQuery` → `TILE_TOKEN_SECRET` dari env →
  `verifyTileToken(...)` → tanpa token valid: 401.
- Validasi parameter (baris 230–236), Referer (baris 239–243),
  rate limit tile 300/menit/IP (baris 246–267, `TILE_RATE_MAX`
  baris 73; gagal → 503, lewat → 429 + `Retry-After`).
- Upstream hardcode (baris 77, 279): hanya
  `https://basemaps.cartocdn.com/rastertiles/...`; TIDAK ADA
  header/kredensial pengguna yang diteruskan (hanya `User-Agent:
  SEWAAN-tile-proxy/2.0`); timeout 10 detik (baris 80, 284).
- Respons dibatasi (baris 84, 154–191 `readUpstreamCapped`,
  295–303): hanya `image/png`, maksimum 1 MB (cek `Content-Length`
  DAN pembacaan streaming) → selebihnya 502.

### Gerbang handler tile-token — `tile-token/index.ts`

- POST saja (405 bila bukan POST); Referer (403 bila tidak
  diizinkan); rate limit penerbitan token 10/menit/IP
  (`TOKEN_RATE_MAX = 10`, baris 45; pemanggilan baris 112; gagal →
  503, lewat → 429 + `Retry-After`); secret dari env; terbitkan
  token; log hanya `fn/status/ip` yang disamarkan (token TIDAK
  PERNAH di-log).

---

## 6. Yang masih BELUM DIUJI (dengan hambatan)

| # | Yang belum diuji | Hambatan |
|---|---|---|
| 1 | Tile tampil di browser nyata (Leaflet, marker, atribusi) | Butuh deployment + browser nyata; subagen tidak memakai browser live |
| 2 | Perilaku atomik UPSERT rate limit di Postgres asli (termasuk permintaan bersamaan) | Migrasi 0007 belum dijalankan; tidak ada proyek Supabase (K-1); mesin ini tanpa `psql` |
| 3 | Fail closed saat DB Cloud benar-benar down | Butuh deployment + DB nyata |
| 4 | Timeout/error/ukuran respons terhadap CARTO asli | Butuh deployment + kunci CARTO asli (baru, setelah rotasi) |
| 5 | Penghitungan 10/menit/IP penerbitan token terhadap DB nyata | Butuh deployment + migrasi 0007 jalan |
| 6 | Eksekusi migrasi 0007 (SQL hanya ditinjau, belum dijalankan) | Tidak ada database Supabase; tanpa `psql` |
| 7 | Pembersihan baris lama (oportunistik 2%) dalam jangka panjang | Butuh deployment + waktu berjalan |
| 8 | Ketersediaan `pg_cron` di Supabase Free | Belum diverifikasi; hanya disebut rencana Phase 8 di migrasi 0003 — JANGAN diklaim sebelum dicek di Dashboard |
| 9 | Fallback alamat + koordinat manual (D9) terhadap proxy yang sudah di-deploy | Butuh deployment + pengujian browser (fallback TIDAK diubah dalam pekerjaan ini) |
| 10 | `supabase secrets set` + `supabase functions deploy` (perintah deploy) | Butuh proyek Supabase (K-1) + secret; JANGAN dijalankan sebelum itu |

## 7. Penutup

- **Lokal:** `deno check` lolos untuk kedua fungsi dan modul bersama;
  `deno test` **44 lolos, 0 gagal**; grep kebocoran secret **0 nilai
  asli**; satu cacat nyata (fallback path tanpa `tile-proxy`)
  ditemukan test dan sudah diperbaiki.
- **Belum dibuktikan:** segala hal di §6. Proxy **TIDAK BOLEH**
  diklaim aman atau siap produksi hanya dari pemeriksaan source code
  dan test lokal ini.
- **Tidak dilakukan dalam pekerjaan ini (sesuai perintah):** deploy,
  publish, integrasi Leaflet, perubahan fallback D9, aktivasi layanan
  berbayar/billing. Berhenti di laporan ini; langkah berikutnya
  menunggu instruksi pemilik.
