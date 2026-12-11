-- Bersih-bersih 6 pesanan lama pelanggar aturan alamat.
-- DISETUJUI RIKI 11 Des 2026 (termasuk 0010 yang payment-nya PAID —
-- Riki sudah diberi tahu: bila ia sungguh membayar, uangnya ada di
-- merchant Shopee-nya sendiri; menghapus hanya menghilangkan catatan
-- di aplikasi).
--
-- Alasan: 6 pesanan ini dibuat 10–11 Des 2026, sebelum migrasi 0032
-- ada, dengan alamat kosong/terlalu pendek. Selama mereka ada,
-- VALIDATE CONSTRAINT bookings_location_required tidak bisa jalan,
-- dan dua yang masih pending (0003, 0010) MEMBEKU (UPDATE apa pun
-- ditolak CHECK 23514 — tidak bisa diterima/ditolak/dibatalkan dari
-- aplikasi).
--
-- Data terverifikasi dari cloud (11 Des 2026):
--   0002 = 66abc4bd-aefe-4503-9cf2-f4dd150f3326 (rejected, 4 karakter,
--          payment qris expired)
--   0003 = 6324978f-b88c-492a-88e5-972b63546137 (pending, kosong,
--          payment tunai unpaid)
--   0007 = ab686a48-bdea-4362-b81d-6ab6c3764c5c (rejected, kosong,
--          payment tunai unpaid)
--   0009 = 2f239648-c6fd-43e1-9775-794a7f3cfac8 (cancelled, 4 karakter,
--          payment qris failed)
--   0010 = a283c607-7bc1-496b-897b-42dc29be8d71 (pending, 4 karakter,
--          payment qris PAID — uang SUDAH dibayar; menghapus pesanan
--          ini menghapus catatan pembayarannya juga)
--   0012 = 1e700459-1be0-4508-aa02-1f9775800706 (rejected, "p",
--          payment tunai unpaid)
--   complaints = 0, commissions = 0, booking_status_history = 4
--   (ikut CASCADE). FK sama seperti cleanup 0013–0017.
--
-- Alternatif bila Riki ingin mempertahankan catatan bayar 0010:
-- isi alamat keenamnya dengan teks jujur (mis. "Alamat tidak
-- tercatat (pesanan lama sebelum aturan alamat)") — mereka tidak
-- lagi membeku dan VALIDATE bisa jalan tanpa menghapus apa pun.
-- File ini adalah jalur HAPUS; jangan jalankan tanpa persetujuan.
--
-- Urutan hapus: notifications (9 baris) -> payments (6) -> bookings (6).
-- PENTING (pelajaran 11 Des 16:44 WIB, percobaan pertama GAGAL +
-- rollback, tidak ada yang terhapus): FK notifications.booking_id
-- adalah SET NULL, dan trigger guard_notifications_update() menolak
-- UPDATE apa pun ke notifications kecuali menandai dibaca — jadi
-- menghapus bookings langsung memicu UPDATE SET NULL yang ditolak
-- guard. Baris notifications keenam pesanan ini HARUS dihapus dulu
-- supaya SET NULL tidak pernah jalan. conversations dan
-- partner_emergency_alerts: 0 baris terkait (terverifikasi cloud),
-- tidak perlu ditangani.
--
-- Setelah file ini berhasil: jalankan supabase/run-validate-0032.sh.

BEGIN;

DO $$
DECLARE
  n int;
BEGIN
  -- Tepat 6 baris target, berkode 0002/0003/0007/0009/0010/0012.
  SELECT count(*) INTO n FROM public.bookings
   WHERE id IN (
    '66abc4bd-aefe-4503-9cf2-f4dd150f3326',
    '6324978f-b88c-492a-88e5-972b63546137',
    'ab686a48-bdea-4362-b81d-6ab6c3764c5c',
    '2f239648-c6fd-43e1-9775-794a7f3cfac8',
    'a283c607-7bc1-496b-897b-42dc29be8d71',
    '1e700459-1be0-4508-aa02-1f9775800706'
   );
  IF n <> 6 THEN
    RAISE EXCEPTION 'pengaman gagal: jumlah pesanan target bukan 6 (dapat %)', n;
  END IF;
  SELECT count(*) INTO n FROM public.bookings
   WHERE id IN (
    '66abc4bd-aefe-4503-9cf2-f4dd150f3326',
    '6324978f-b88c-492a-88e5-972b63546137',
    'ab686a48-bdea-4362-b81d-6ab6c3764c5c',
    '2f239648-c6fd-43e1-9775-794a7f3cfac8',
    'a283c607-7bc1-496b-897b-42dc29be8d71',
    '1e700459-1be0-4508-aa02-1f9775800706'
   )
   AND booking_code NOT IN (
    'SWN-20261211-0002', 'SWN-20261211-0003', 'SWN-20261211-0007',
    'SWN-20261211-0009', 'SWN-20261211-0010', 'SWN-20261211-0012'
   );
  IF n <> 0 THEN
    RAISE EXCEPTION 'pengaman gagal: ada ID target yang kodenya bukan 0002/0003/0007/0009/0010/0012';
  END IF;
  -- Status persis seperti terverifikasi (bila berubah, batalkan).
  SELECT count(*) INTO n FROM public.bookings
   WHERE (id, status) NOT IN (
    ('66abc4bd-aefe-4503-9cf2-f4dd150f3326'::uuid, 'rejected'),
    ('6324978f-b88c-492a-88e5-972b63546137'::uuid, 'pending'),
    ('ab686a48-bdea-4362-b81d-6ab6c3764c5c'::uuid, 'rejected'),
    ('2f239648-c6fd-43e1-9775-794a7f3cfac8'::uuid, 'cancelled'),
    ('a283c607-7bc1-496b-897b-42dc29be8d71'::uuid, 'pending'),
    ('1e700459-1be0-4508-aa02-1f9775800706'::uuid, 'rejected')
   )
   AND id IN (
    '66abc4bd-aefe-4503-9cf2-f4dd150f3326',
    '6324978f-b88c-492a-88e5-972b63546137',
    'ab686a48-bdea-4362-b81d-6ab6c3764c5c',
    '2f239648-c6fd-43e1-9775-794a7f3cfac8',
    'a283c607-7bc1-496b-897b-42dc29be8d71',
    '1e700459-1be0-4508-aa02-1f9775800706'
   );
  IF n <> 0 THEN
    RAISE EXCEPTION 'pengaman gagal: ada pesanan target yang statusnya berubah';
  END IF;
  -- Semuanya masih melanggar aturan alamat (bila sudah beralamat,
  -- datanya sudah berubah — batalkan).
  SELECT count(*) INTO n FROM public.bookings
   WHERE id IN (
    '66abc4bd-aefe-4503-9cf2-f4dd150f3326',
    '6324978f-b88c-492a-88e5-972b63546137',
    'ab686a48-bdea-4362-b81d-6ab6c3764c5c',
    '2f239648-c6fd-43e1-9775-794a7f3cfac8',
    'a283c607-7bc1-496b-897b-42dc29be8d71',
    '1e700459-1be0-4508-aa02-1f9775800706'
   )
   AND NOT (length(btrim(coalesce(address_snapshot, ''))) < 10
     AND address_id IS NULL
     AND (latitude IS NULL OR longitude IS NULL));
  IF n <> 0 THEN
    RAISE EXCEPTION 'pengaman gagal: ada pesanan target yang sudah beralamat';
  END IF;
END $$;

-- 0) Hapus notifications dulu (9 baris) — kalau tidak, FK SET NULL
--    memicu UPDATE yang ditolak guard_notifications_update().
DELETE FROM public.notifications
 WHERE booking_id IN (
  '66abc4bd-aefe-4503-9cf2-f4dd150f3326',
  '6324978f-b88c-492a-88e5-972b63546137',
  'ab686a48-bdea-4362-b81d-6ab6c3764c5c',
  '2f239648-c6fd-43e1-9775-794a7f3cfac8',
  'a283c607-7bc1-496b-897b-42dc29be8d71',
  '1e700459-1be0-4508-aa02-1f9775800706'
 );

-- 1) Hapus payments (FK RESTRICT): 6 baris (0010 PAID — lihat
--    catatan di atas file).
DELETE FROM public.payments
 WHERE booking_id IN (
  '66abc4bd-aefe-4503-9cf2-f4dd150f3326',
  '6324978f-b88c-492a-88e5-972b63546137',
  'ab686a48-bdea-4362-b81d-6ab6c3764c5c',
  '2f239648-c6fd-43e1-9775-794a7f3cfac8',
  'a283c607-7bc1-496b-897b-42dc29be8d71',
  '1e700459-1be0-4508-aa02-1f9775800706'
 );

-- 2) Hapus bookings. Yang ikut otomatis (FK): booking_status_history /
--    reviews / partner_live_locations CASCADE; notifications /
--    conversations / partner_emergency_alerts SET NULL.
DELETE FROM public.bookings
 WHERE id IN (
  '66abc4bd-aefe-4503-9cf2-f4dd150f3326', -- SWN-20261211-0002
  '6324978f-b88c-492a-88e5-972b63546137', -- SWN-20261211-0003
  'ab686a48-bdea-4362-b81d-6ab6c3764c5c', -- SWN-20261211-0007
  '2f239648-c6fd-43e1-9775-794a7f3cfac8', -- SWN-20261211-0009
  'a283c607-7bc1-496b-897b-42dc29be8d71', -- SWN-20261211-0010 (PAID)
  '1e700459-1be0-4508-aa02-1f9775800706'  -- SWN-20261211-0012
 );

COMMIT;

-- Verifikasi (ketiga angka harus 0):
SELECT count(*) AS notifications_pelanggar_tersisa FROM public.notifications
 WHERE booking_id IN (
  '66abc4bd-aefe-4503-9cf2-f4dd150f3326',
  '6324978f-b88c-492a-88e5-972b63546137',
  'ab686a48-bdea-4362-b81d-6ab6c3764c5c',
  '2f239648-c6fd-43e1-9775-794a7f3cfac8',
  'a283c607-7bc1-496b-897b-42dc29be8d71',
  '1e700459-1be0-4508-aa02-1f9775800706'
 );
SELECT count(*) AS bookings_pelanggar_tersisa FROM public.bookings
 WHERE booking_code IN (
  'SWN-20261211-0002', 'SWN-20261211-0003', 'SWN-20261211-0007',
  'SWN-20261211-0009', 'SWN-20261211-0010', 'SWN-20261211-0012'
 );
SELECT count(*) AS payments_pelanggar_tersisa FROM public.payments
 WHERE booking_id IN (
  '66abc4bd-aefe-4503-9cf2-f4dd150f3326',
  '6324978f-b88c-492a-88e5-972b63546137',
  'ab686a48-bdea-4362-b81d-6ab6c3764c5c',
  '2f239648-c6fd-43e1-9775-794a7f3cfac8',
  'a283c607-7bc1-496b-897b-42dc29be8d71',
  '1e700459-1be0-4508-aa02-1f9775800706'
 );
