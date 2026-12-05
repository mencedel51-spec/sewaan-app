# SEWAAN — Edge Function: tile-token

Menerbitkan token sesi HMAC singkat untuk `tile-proxy`.

## Cara kerja

- `POST /functions/v1/tile-token` → `{ "token": "v1.<exp>.sewaan-tile.<ip_hash>.<sig>", "expires_at": 123 }`
- Token berlaku **10 menit**, audience tetap `sewaan-tile`, terikat
  hash IP peminta, signature HMAC-SHA256 memakai secret server-side
  `TILE_TOKEN_SECRET` (TERPISAH dari `CARTO_API_KEY`).
- Verifikasi signature memakai `crypto.subtle.verify` (timing-safe).
  Lihat `../_shared/token.ts` (`issueTileToken`, `verifyTileToken`).

## Batas penerbitan token

- **10 token/menit/IP** (scope `token`, tabel `tile_rate_limits`,
  migrasi 0007) — TERPISAH dan JAUH LEBIH KETAT dari rate limit tile
  (300/menit/IP), agar endpoint ini tidak bisa dipakai menerbitkan
  token tanpa batas.
- Bila pengecekan rate limit gagal: **FAIL CLOSED (503)**.
- Bila lewat batas: 429 + header `Retry-After`.
- Pemeriksaan Referer/Origin (allowlist `CARTO_ALLOWED_REFERERS`)
  sebagai lapisan tambahan; tanpa Referer yang diizinkan: 403.

## Keterbatasan (jujur)

- Endpoint ini di-deploy **TANPA verifikasi JWT** (`--no-verify-jwt`)
  karena prototipe BELUM punya autentikasi pengguna. Perlindungannya
  adalah ikatan IP + audience + masa berlaku singkat + rate limit.
  **Ini BUKAN autentikasi pengguna.** Di aplikasi penuh, endpoint ini
  **WAJIB** memakai verify-jwt Supabase Auth.
- Token diteruskan sebagai query `?t=` karena tile dimuat `<img>`.
  Token bisa terlihat di URL (riwayat browser / log pihak ketiga);
  risikonya ditekan oleh masa berlaku 10 menit + ikatan IP.
- IP binding adalah defense-in-depth, BUKAN identitas (lihat
  `../_shared/tile_validate.ts` — `clientIp`).

## Deploy (menunggu K-1)

```bash
cd sewaan-app
supabase db push  # migrasi 0007 (tabel + RPC rate limit)
supabase secrets set TILE_TOKEN_SECRET=YOUR_RANDOM_TILE_TOKEN_SECRET
supabase secrets set CARTO_ALLOWED_REFERERS="muse.ai,sewaan.pages.dev"
supabase functions deploy tile-token --no-verify-jwt
```

`TILE_TOKEN_SECRET` adalah string acak panjang (mis. 64 karakter
heksadesimal dari generator acak) yang disimpan langsung sebagai
Secret — jangan kirim nilainya lewat chat, file, atau commit.

## Pengujian

- Integration test lokal (Deno, stub RPC): `tile-proxy/tile_token_test.ts`
- Hasil aktual + status kasus audit: `tile-proxy/AUDIT-V2.md`.

## File terkait

- `index.ts` — implementasi penerbit token
- `../_shared/token.ts` — issue/verify token
- `../_shared/rate_limit.ts` — rate limit via RPC (fail closed)
- `../tile-proxy/AUDIT-V2.md` — laporan audit v2
