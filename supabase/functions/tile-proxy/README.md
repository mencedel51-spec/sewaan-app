# SEWAAN — Edge Function: tile-proxy (HARDENED v2)

Proxy tile CARTO Basemaps Voyager (dan varian `light_all` / `dark_all`)
untuk peta Leaflet di aplikasi SEWAAN.

## Mengapa ada proxy ini?

Kunci API CARTO **tidak boleh** ada di source code, browser, APK, log,
atau repository. Leaflet di browser tidak bisa memegang kredensial,
jadi kunci disimpan sebagai Supabase Secret dan hanya dibaca di sisi
server oleh fungsi ini. Client hanya memanggil URL fungsi — tanpa kunci.

## Alur token (wajib sebelum tile)

Tile TIDAK bisa diminta langsung. Client harus:

1. `POST /functions/v1/tile-token` → menerima
   `{ "token": "v1.<exp>.sewaan-tile.<ip_hash>.<sig>", "expires_at": 123 }`
   (berlaku 10 menit, terikat hash IP peminta).
2. Memakai token itu sebagai `?t=<token>` pada setiap URL tile sampai
   kedaluwarsa, lalu meminta token baru.

Tanpa token valid: **401**. Token palsu, kedaluwarsa, audience lain,
atau dipakai dari IP berbeda: **401**. Detail alasan tidak dirinci ke
client (semua 401) agar tidak memberi petunjuk penyerang.

## Yang dilakukan fungsi ini (berurutan)

1. **Token sesi HMAC** — signature diverifikasi timing-safe lewat
   `crypto.subtle.verify` (`_shared/token.ts`, `verifyTileToken`);
   format, kedaluwarsa, audience `sewaan-tile`, dan ikatan IP diperiksa.
   Referer BUKAN satu-satunya mekanisme autentikasi.
2. **Validasi parameter SEBELUM fetch** — `style` hanya dari allowlist
   (`voyager`, `light_all`, `dark_all`); `z` 0–20; `x`/`y` 0 sampai
   2^z − 1; suffix `.png`/`@2x.png`; query hanya `?t=`; path WAJIB
   mengandung segmen `tile-proxy` (traversal yang dinormalkan URL
   menjadi path tanpa segmen itu ditolak). Parameter tidak valid: 400.
3. **Pemeriksaan Referer/Origin** — hostname harus cocok dengan
   `CARTO_ALLOWED_REFERERS` (cocok persis atau subdomain). Tanpa
   Referer yang diizinkan: 403. Lapisan tambahan, bukan satu-satunya.
4. **Rate limiting berbasis TABEL Postgres** (migrasi 0007,
   `tile_rate_limits` + RPC `check_tile_rate_limit`) — 300
   request/menit/IP (scope `tile`), UPSERT atomik, tahan restart.
   Bila pengecekan gagal: **FAIL CLOSED (503)**, jangan lolos.
   Bila lewat: 429 + header `Retry-After`.
5. **Teruskan ke CARTO** — host HARDCODE
   `https://basemaps.cartocdn.com/rastertiles/{style}/{z}/{x}/{y}{r}.png?key=<secret>`
   dengan header `User-Agent: SEWAAN-tile-proxy/2.0` yang jujur.
   **Bukan open proxy:** tidak ada host/path/URL/header/kredensial
   pemanggil yang diteruskan ke upstream.
6. **Batas respons upstream** — timeout 10 detik; hanya
   `Content-Type: image/png` yang diteruskan; ukuran maksimum 1 MB
   (diperiksa dari `Content-Length` DAN dari pembacaan streaming —
   lebih dari itu: 502). Upstream gagal / bukan gambar / terlalu
   besar: 502 dengan JSON error generik.
7. **Balasan** — gambar PNG (`Content-Type: image/png`) dengan
   `Cache-Control: public, max-age=86400` (browser/CDN boleh cache
   1 hari).
8. **Log aman** — log hanya berisi `style`, `z`, `x`, `y`, status,
   dan IP yang disamarkan (IPv4: `a.b.*.*`). Kunci, secret, token
   lengkap, dan data pribadi TIDAK PERNAH ditulis ke log, respons
   error, atau file.

## IP binding: defense-in-depth, BUKAN identitas

IP diambil dari entri **terakhir** `x-forwarded-for` (yang ditambahkan
edge tepercaya) — bukan entri pertama, karena entri pertama dapat
dipalsukan client. Namun IP dari header tetap BUKAN identitas
tepercaya: NAT/CGNAT membuat banyak pengguna berbagi satu IP publik,
dan rantai proxy di hulu edge berada di luar kendali fungsi ini.
Karena itu ikatan IP hanya mempersulit pencurian token dan membatasi
banjir per IP. Perlindungan utama tetap: secret HMAC server-side +
masa berlaku token 10 menit + rate limit + rotasi kunci bila terekspos.
Di aplikasi penuh, `tile-token` WAJIB memakai verify-jwt Supabase Auth.

## Deploy (menunggu K-1)

> **Ketergantungan K-1:** proyek Supabase (`sewaan-dev`) BELUM dibuat.
> Perintah di bawah ini baru bisa dijalankan setelah Riki membuat
> proyek Supabase Free. Jangan klaim fungsi ini sudah live sebelum
> deploy benar-benar dijalankan dan diuji.

```bash
cd sewaan-app

# 1. Terapkan migrasi rate limit (0007) ke database.
supabase db push

# 2. Isi Secret (ganti YOUR_CARTO_API_KEY dengan kunci BARU dari
#    dashboard CARTO — kunci LAMA yang pernah terekspos sudah dicabut
#    dan TIDAK BOLEH dipakai lagi). JANGAN pernah menulis nilai kunci
#    di file, chat, atau commit.
supabase secrets set CARTO_API_KEY=YOUR_CARTO_API_KEY

# 3. Secret token HMAC — TERPISAH dari CARTO_API_KEY. Buat string acak
#    panjang (mis. 64 karakter heksadesimal dari generator acak) dan
#    simpan langsung sebagai Secret; jangan kirim nilainya lewat chat.
supabase secrets set TILE_TOKEN_SECRET=YOUR_RANDOM_TILE_TOKEN_SECRET

# 4. Allowlist domain yang boleh memanggil proxy (dipisah koma).
#    Isi dengan domain aplikasi SEWAAN yang sebenarnya.
supabase secrets set CARTO_ALLOWED_REFERERS="muse.ai,sewaan.pages.dev"

# 5. Deploy KEDUA fungsi TANPA verifikasi JWT (wajib): Leaflet memuat
#    tile lewat <img> dan tidak bisa mengirim header Authorization;
#    tile-token dipanggil dari JS prototipe yang belum punya JWT.
#    Di aplikasi penuh, tile-token WAJIB beralih ke verify-jwt.
supabase functions deploy tile-proxy --no-verify-jwt
supabase functions deploy tile-token --no-verify-jwt
```

Pengujian lokal (tidak aman untuk produksi):

```bash
# Hanya untuk pengujian lokal: matikan pemeriksaan Referer.
supabase secrets set CARTO_ALLOW_ANY_REFERER=true
# WAJIB dicabut sebelum produksi:
supabase secrets unset CARTO_ALLOW_ANY_REFERER
```

## Memanggil dari Leaflet (SETELAH deploy + pengujian — bukan sekarang)

```js
// 1. Ambil token sesi (berlaku 10 menit) — ganti <PROJECT_REF> dengan
//    ref proyek Supabase setelah K-1 selesai.
const res = await fetch('https://<PROJECT_REF>.supabase.co/functions/v1/tile-token', {
  method: 'POST',
  headers: { 'Content-Type': 'application/json' },
  body: '{}',
});
const { token } = await res.json();

// 2. Pakai token itu sebagai ?t= pada URL tile-proxy.
L.tileLayer(
  `https://<PROJECT_REF>.supabase.co/functions/v1/tile-proxy/voyager/{z}/{x}/{y}.png?t=${token}`,
  {
    attribution:
      '© <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors, ' +
      '© <a href="https://carto.com/attribution/">CARTO</a>',
    maxZoom: 20,
  },
).addTo(map);
// Bila token kedaluwarsa (tile mulai 401), minta token baru dan buat
// ulang layer. Integrasi ini dilakukan SETELAH deployment + pengujian.
```

Format URL yang diterima:

- `/tile-proxy/voyager/{z}/{x}/{y}.png?t=<token>` — style eksplisit
- `/tile-proxy/{z}/{x}/{y}.png?t=<token>` — style default `voyager`
- Retina: `{y}@2x.png` (mis. `123@2x.png`)
- Style yang diizinkan: `voyager`, `light_all`, `dark_all`

## Fallback tetap berfungsi

Perubahan ini TIDAK mengubah fallback prototipe: input alamat teks +
koordinat manual (D9) tetap bekerja tanpa peta. Bila proxy tidak
tersedia (kuota habis, deployment belum ada, tile gagal), aplikasi
menampilkan fallback alamat + koordinat manual — jangan klaim peta
lolos tanpa bukti tile termuat di browser nyata.

## Kebutuhan invokasi Supabase (terpisah dari kuota CARTO)

Asumsi: satu tampilan peta memuat ~15 tile (viewport ponsel + zoom
sekitar) dan 1 token sesi per kunjungan.

| Item | Rumus | Hasil |
|---|---|---|
| Invokasi per tampilan peta | 15 tile + 1 token | ~16 invokasi |
| Batas Supabase Free | 500.000 invokasi/bulan | — |
| Tampilan peta/bulan (Supabase) | 500.000 ÷ 16 | **~31.000** |
| Cache browser 1 hari | `max-age=86400` | mengurangi pemuatan ulang area sama |

**Batas yang mengikat adalah invokasi Supabase (~31.000 tampilan
peta/bulan).** Bila kuota terlampaui, tile gagal dimuat dan aplikasi
menampilkan fallback — bukan error berbayar (tidak ada billing aktif).

## Penggunaan kuota CARTO (terpisah)

| Item | Rumus | Hasil |
|---|---|---|
| Tile per tampilan peta | ~15 tile | — |
| Batas CARTO gratis komersial | 1.000.000 tile/bulan | — |
| Tampilan peta/bulan (CARTO) | 1.000.000 ÷ 15 | **~66.000** |

Kuota CARTO lebih longgar dari batas Supabase, jadi Supabase yang
mengikat. Atribusi wajib tampil: `© OpenStreetMap contributors,
© CARTO`.

## Pembersihan tabel rate limit

Baris lama dibersihkan **oportunistik** di dalam RPC
`check_tile_rate_limit` (peluang 2% per panggilan menghapus jendela
> 1 jam). `pg_cron` **BELUM terverifikasi** ketersediaannya di
Supabase Free (hanya disebut sebagai rencana Phase 8 di migrasi
0003) — jangan klaim pg_cron berjalan sebelum diaktifkan +
diverifikasi di Dashboard. Pembersihan oportunistik cukup untuk
prototipe (satu baris per IP per scope per menit).

## Batasan (jujur)

- **Fungsi ini belum di-deploy dan belum diuji live** (menunggu K-1).
  Bukti pengujian lokal ada di `AUDIT-V2.md`. Jangan klaim proxy aman
  atau siap produksi hanya dari pemeriksaan source code.
- **Migrasi 0007 belum dijalankan** (belum ada database Supabase;
  mesin ini tanpa `psql`). SQL-nya hanya ditinjau, belum dieksekusi.
- **Rate limit mengandalkan database.** Bila DB tidak terjangkau,
  fungsi menolak 503 (fail closed) — peta tidak tampil sampai DB pulih.
- **Kunci harus dirotasi bila terekspos.** Kunci lama yang pernah
  tampil di source/chat/tautan publik HARUS dicabut di dashboard
  CARTO dan diganti kunci baru, lalu Secret diperbarui.
- **Data persona di prototipe:** penghapusan data persona dari
  konstanta contoh di 27 layar dikerjakan builder prototipe
  (menurut laporannya, grep 0 kemunculan) — dicatat di sini sebagai
  bukti tingkat source dari builder tersebut, BUKAN hasil kerja
  fungsi ini dan BUKAN diverifikasi ulang di sini.

## Secret yang dipakai

| Secret | Wajib | Keterangan |
|---|---|---|
| `CARTO_API_KEY` | Ya | Kunci API CARTO BARU (kunci lama yang terekspos dicabut) — server-side saja |
| `TILE_TOKEN_SECRET` | Ya | Secret HMAC token sesi, TERPISAH dari CARTO_API_KEY |
| `CARTO_ALLOWED_REFERERS` | Ya (produksi) | Domain dipisah koma, mis. `muse.ai,sewaan.pages.dev` |
| `CARTO_ALLOW_ANY_REFERER` | Tidak | `true` hanya untuk pengujian lokal; cabut sebelum produksi |
| `SUPABASE_URL` / `SUPABASE_SERVICE_ROLE_KEY` | Otomatis | Disediakan platform Edge Functions (untuk RPC rate limit); jangan set manual |

## Pengujian

- Unit + integration test lokal (Deno): `deno test --allow-all supabase/functions/tile-proxy/`
- Hasil aktual + status 11 kasus audit: `AUDIT-V2.md` di folder ini.

## File terkait

- `index.ts` — implementasi proxy
- `../tile-token/index.ts` — penerbit token sesi HMAC
- `../_shared/token.ts` — issue/verify token (HMAC, audience, IP binding)
- `../_shared/tile_validate.ts` — validasi path/query, maskIp, clientIp
- `../_shared/rate_limit.ts` — rate limit via RPC (fail closed)
- `../../migrations/0007_tile_rate_limits.sql` — tabel + RPC rate limit
- `*_test.ts`, `test_helpers.ts` — Deno.test (44 test, stub lokal)
- `AUDIT-V2.md` — laporan audit v2 (bukti lokal + yang BELUM DIUJI)
