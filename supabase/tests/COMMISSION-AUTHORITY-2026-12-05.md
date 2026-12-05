# SEWAAN — Otoritas Komisi & Waktu Penguncian Harga

Dokumen keputusan P1, 5 Des 2026 (SECURITY HARDENING PHASE 2).
Implementasi: `supabase/migrations/0008_security_remediation.sql`
(`get_commission_rate()`, `guard_bookings_price_insert()`,
`transition_booking()`). Uji: `S-D2-*` di
`supabase/tests/test_security_0008.sql`.

## Aturan (keputusan)

1. **Snapshot saat INSERT.** `bookings.service_price / service_fee /
   total_price / commission_amount / partner_amount` adalah **snapshot
   yang dikunci saat INSERT**, dihitung dari harga server saat itu:
   - `service_price` = `partner_services.price` (harga final per mitra),
   - `service_fee` = `platform_settings.service_fee_default`,
   - `total_price` = `service_price + service_fee`,
   - `commission_amount` = `round(total_price * commission_rate / 100)`,
     dengan `commission_rate` = `platform_settings.commission_rate_percent`
     saat INSERT,
   - `partner_amount` = `total_price - commission_amount`.
   - Nilai dari klien TIDAK dipercaya: `guard_bookings_price_insert()`
     menghitung ulang semuanya dari server dan MENOLAK (`RAISE
     EXCEPTION`) bila satu pun berbeda. UPDATE langsung atas kelima kolom
     dilarang `guard_bookings_update()` (diuji `S-D2-upd-auth`,
     `S-D2-upd-svc`).
2. **Baris `commissions` adalah sumber otoritatif untuk payout.**
   Baris dibentuk SEKALI oleh `transition_booking()` saat transisi ke
   `completed` pertama kali (bukan dari `disputed`), memakai rate yang
   berlaku **saat completed**. Rate yang tersimpan di
   `commissions.rate_percent` + `commission_amount` / `partner_amount`
   adalah angka yang dipakai payout mitra — bukan snapshot `bookings`.
3. **Sinkronisasi saat completed.** Agar (1) dan (2) tidak pernah
   berbeda setelah selesai, `transition_booking()` — tepat setelah
   `INSERT ... INTO commissions ... ON CONFLICT DO NOTHING` — menjalankan
   `UPDATE bookings SET commission_amount / partner_amount =
   commissions.*` (membaca kembali baris `commissions`, bukan menghitung
   ulang). UPDATE ini lolos `guard_bookings_update()` karena flag
   internal masih `true`, dan tidak menaikkan counter (status tidak
   berubah pada UPDATE ini). Bila rate TIDAK berubah antara INSERT dan
   completed, sinkronisasi adalah no-op (nilai sama). Bila rate BERUBAH,
   snapshot `bookings` **ditimpa** dengan nilai `commissions` (rate saat
   completed). Diuji `S-D2-sync`.
4. **Sengketa.** `completed -> disputed -> cancelled` (putusan admin)
   membatalkan komisi (`commissions.payout_status = 'rejected'`);
   `disputed -> completed` (putusan admin "tetap selesai") TIDAK
   membentuk komisi baru dan TIDAK menyinkronkan ulang (baris
   `commissions` dari penyelesaian pertama tetap berlaku).

## Waktu kunci (ringkas)

| Peristiwa | Nilai yang berlaku |
|---|---|
| INSERT booking | Harga + rate **saat INSERT** (snapshot `bookings`) |
| `completed` pertama kali | Rate **saat completed** -> baris `commissions` (otoritatif payout); `bookings` diselaraskan ke baris ini |
| Setelah `completed` | `bookings` == `commissions` (selalu; bila berbeda, itu bug) |
| Rate berubah di antara INSERT dan completed | Payout memakai rate saat completed; snapshot INSERT tertimpa oleh sinkronisasi |
| Rate berubah setelah completed | TIDAK berpengaruh — `commissions` sudah terbentuk dan `bookings` sudah selaras; tidak ada penghitungan ulang |

## Validasi konfigurasi (fail-closed)

- `commission_rate_percent`: hanya integer `0-100`. Key **tidak ada**
  (tidak ada baris) -> `0`, sesuai seed 0003 (`'0'`, K-6: rate 0
  menunggu keputusan Riki). Key **ada** tapi nilainya `''` /
  non-angka / negatif / desimal / `>100` -> `get_commission_rate()`
  `RAISE EXCEPTION`. Dampak: `transition_booking()` ke `completed` dan
  `guard_bookings_price_insert()` ikut gagal — booking tidak bisa
  selesai dan booking baru tidak bisa dibuat sampai konfigurasi
  diperbaiki. Itu disengaja: konfigurasi rusak harus gagal terlihat,
  bukan membentuk komisi 0 yang salah.
- `service_fee_default`: pola yang sama di
  `guard_bookings_price_insert()`. Key tidak ada -> `0` (seed 0003).
  Key ada tapi `''` / non-angka / negatif / desimal -> `RAISE
  EXCEPTION`.
- `booking_response_timeout_minutes` (dipakai `auto_cancel_stale_pending`)
  MASIH memakai pola lama (nilai rusak diam-diam jadi 15) — di luar
  ruang lingkup P1 ini; dicatat sebagai risiko sisa.

## Yang terjadi bila rate berubah antara INSERT dan completed

Contoh (diuji `S-D2-sync`): booking dibuat saat rate `0` — snapshot
`bookings` = komisi `0`, partner `100000`. Sebelum selesai, admin ubah
rate menjadi `10%`. Saat `completed`: `commissions` terbentuk dengan
rate `10%`, komisi `10000`, partner `90000`; sinkronisasi menimpa
snapshot `bookings` menjadi komisi `10000`, partner `90000`. Payout
mitra = `90000` (dari `commissions`). Pelanggan TIDAK ditagih ulang —
`total_price` tidak berubah (hanya pembagian komisi/mitra yang berubah).

## Batasan yang diketahui

- Komisi dihitung dari `total_price` (harga + fee), bukan dari
  `service_price` saja. Bila kebijakan berubah (mis. komisi hanya dari
  harga layanan), ubah KETIGA tempat sekaligus: `guard_bookings_price_insert()`,
  `transition_booking()`, dan dokumen ini — plus uji `S-D-price`,
  `S-D2-*`.
- Tidak ada penguncian rate per booking (mis. menyimpan rate saat INSERT
  untuk dipakai saat completed). Keputusan ini sadar: sumber otoritatif
  tunggal adalah baris `commissions` saat completed; snapshot INSERT
  hanya bersifat informatif sebelum selesai. Bila Riki kelak memutuskan
  rate harus dikunci sejak pemesanan, tambahkan kolom `rate_percent` di
  `bookings` dan pakai nilai itu di `transition_booking()`.
- `v_rate` di `transition_booking()` bertipe `numeric`, tetapi
  `get_commission_rate()` kini hanya mengembalikan integer `0-100`.
