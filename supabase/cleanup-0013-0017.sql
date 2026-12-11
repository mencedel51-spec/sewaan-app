-- Bersih-bersih pesanan uji 0013–0017 (DISETUJUI Riki 11 Des 2026:
-- 0013–0016 disetujui ~12:44 WIB; 0017 ditambah "hapus saja sekalian").
--
-- Alasan: CHECK bookings_location_required (migrasi 0032, NOT VALID)
-- ditegakkan pada SETIAP UPDATE baris — pesanan uji 0013–0016
-- (snapshot kosong) tidak bisa Terima/Tolak/Batal dari aplikasi
-- (PostgrestException 23514). 0017 sendiri beralamat VALID
-- ("Jl Kodok Rt 04") tapi Riki meminta ikut dihapus karena ini semua
-- pesanan uji. Hapus di level database adalah jalan keluarnya.
--
-- Data terverifikasi dari cloud (11 Des 2026, sebelum hapus):
--   5 bookings, semua pending:
--     0013 = 82a0532e-54c9-4d9f-bb0a-8727010063d4 (snapshot kosong)
--     0014 = 6ab2909b-7858-44be-9af1-301a603ec188 (snapshot kosong)
--     0015 = e17c4a44-476d-4af3-a7ef-b87d2b1a0f8d (snapshot kosong)
--     0016 = a6a56f01-4d1b-4b9b-8c4c-b2d323ebf82d (snapshot kosong)
--     0017 = 3bcf3386-519a-4214-9135-5b6d4d5c2f9b (alamat valid)
--   Masing-masing punya SATU payments unpaid (0013/0014/0015/0017
--   tunai, 0016 QRIS). complaints = 0, commissions = 0,
--   booking_status_history = 0 untuk kelimanya.
--   FK: payments/complaints/commissions RESTRICT (payments harus
--   dihapus dulu; complaints/commissions kosong); booking_status_
--   history/reviews/partner_live_locations CASCADE; notifications/
--   conversations/partner_emergency_alerts SET NULL.
--
-- Pengaman di bawah menggagalkan transaksi bila target bukan tepat
-- kelima kode di atas, atau bila salah satunya sudah bukan pending
-- (0017 boleh beralamat — ia dihapus atas persetujuan eksplisit,
-- bukan karena tidak beralamat).
--
-- Setelah file ini berhasil: VALIDATE CONSTRAINT
-- bookings_location_required baru bisa dijalankan (langkah terpisah).

BEGIN;

DO $$
DECLARE
  n int;
BEGIN
  -- Tepat 5 baris target, dan kelimanya berkode 0013–0017.
  SELECT count(*) INTO n FROM public.bookings
   WHERE id IN (
    '82a0532e-54c9-4d9f-bb0a-8727010063d4',
    '6ab2909b-7858-44be-9af1-301a603ec188',
    'e17c4a44-476d-4af3-a7ef-b87d2b1a0f8d',
    'a6a56f01-4d1b-4b9b-8c4c-b2d323ebf82d',
    '3bcf3386-519a-4214-9135-5b6d4d5c2f9b'
   );
  IF n <> 5 THEN
    RAISE EXCEPTION 'pengaman gagal: jumlah pesanan target bukan 5 (dapat %)', n;
  END IF;
  SELECT count(*) INTO n FROM public.bookings
   WHERE id IN (
    '82a0532e-54c9-4d9f-bb0a-8727010063d4',
    '6ab2909b-7858-44be-9af1-301a603ec188',
    'e17c4a44-476d-4af3-a7ef-b87d2b1a0f8d',
    'a6a56f01-4d1b-4b9b-8c4c-b2d323ebf82d',
    '3bcf3386-519a-4214-9135-5b6d4d5c2f9b'
   )
   AND booking_code NOT IN (
    'SWN-20261211-0013', 'SWN-20261211-0014',
    'SWN-20261211-0015', 'SWN-20261211-0016',
    'SWN-20261211-0017'
   );
  IF n <> 0 THEN
    RAISE EXCEPTION 'pengaman gagal: ada ID target yang kodenya bukan 0013–0017';
  END IF;
  -- Semuanya masih pending (bila salah satunya sudah diterima /
  -- dibatalkan, datanya sudah berubah — batalkan).
  SELECT count(*) INTO n FROM public.bookings
   WHERE id IN (
    '82a0532e-54c9-4d9f-bb0a-8727010063d4',
    '6ab2909b-7858-44be-9af1-301a603ec188',
    'e17c4a44-476d-4af3-a7ef-b87d2b1a0f8d',
    'a6a56f01-4d1b-4b9b-8c4c-b2d323ebf82d',
    '3bcf3386-519a-4214-9135-5b6d4d5c2f9b'
   )
   AND status <> 'pending';
  IF n <> 0 THEN
    RAISE EXCEPTION 'pengaman gagal: ada pesanan target yang bukan pending';
  END IF;
  -- 0013–0016 tetap tanpa alamat (bila salah satunya sudah
  -- beralamat, datanya sudah berubah — batalkan).
  SELECT count(*) INTO n FROM public.bookings
   WHERE id IN (
    '82a0532e-54c9-4d9f-bb0a-8727010063d4',
    '6ab2909b-7858-44be-9af1-301a603ec188',
    'e17c4a44-476d-4af3-a7ef-b87d2b1a0f8d',
    'a6a56f01-4d1b-4b9b-8c4c-b2d323ebf82d'
   )
   AND length(btrim(coalesce(address_snapshot, ''))) > 0;
  IF n <> 0 THEN
    RAISE EXCEPTION 'pengaman gagal: ada pesanan 0013–0016 yang sudah beralamat';
  END IF;
END $$;

-- 1) Hapus payments dulu (FK RESTRICT): 5 baris unpaid.
DELETE FROM public.payments
 WHERE booking_id IN (
  '82a0532e-54c9-4d9f-bb0a-8727010063d4',
  '6ab2909b-7858-44be-9af1-301a603ec188',
  'e17c4a44-476d-4af3-a7ef-b87d2b1a0f8d',
  'a6a56f01-4d1b-4b9b-8c4c-b2d323ebf82d',
  '3bcf3386-519a-4214-9135-5b6d4d5c2f9b'
 );

-- 2) Hapus bookings. Yang ikut otomatis (FK): booking_status_history /
--    reviews / partner_live_locations CASCADE; notifications /
--    conversations / partner_emergency_alerts SET NULL.
DELETE FROM public.bookings
 WHERE id IN (
  '82a0532e-54c9-4d9f-bb0a-8727010063d4', -- SWN-20261211-0013
  '6ab2909b-7858-44be-9af1-301a603ec188', -- SWN-20261211-0014
  'e17c4a44-476d-4af3-a7ef-b87d2b1a0f8d', -- SWN-20261211-0015
  'a6a56f01-4d1b-4b9b-8c4c-b2d323ebf82d', -- SWN-20261211-0016
  '3bcf3386-519a-4214-9135-5b6d4d5c2f9b'  -- SWN-20261211-0017
 );

COMMIT;

-- Verifikasi (kedua angka harus 0):
SELECT count(*) AS bookings_0013_0017_tersisa FROM public.bookings
 WHERE booking_code IN (
  'SWN-20261211-0013', 'SWN-20261211-0014',
  'SWN-20261211-0015', 'SWN-20261211-0016',
  'SWN-20261211-0017'
 );
SELECT count(*) AS payments_0013_0017_tersisa FROM public.payments
 WHERE booking_id IN (
  '82a0532e-54c9-4d9f-bb0a-8727010063d4',
  '6ab2909b-7858-44be-9af1-301a603ec188',
  'e17c4a44-476d-4af3-a7ef-b87d2b1a0f8d',
  'a6a56f01-4d1b-4b9b-8c4c-b2d323ebf82d',
  '3bcf3386-519a-4214-9135-5b6d4d5c2f9b'
 );
