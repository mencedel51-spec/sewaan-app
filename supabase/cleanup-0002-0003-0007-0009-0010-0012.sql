-- Bersih-bersih 6 pesanan lama yang melanggar aturan alamat (migrasi 0032)
-- (BELUM DISETUJUI Riki — skrip disiapkan 11 Des 2026 ~13:40 WIB,
-- menunggu persetujuan Riki sebelum dijalankan; JANGAN jalankan
-- tanpa "hapus saja" dari Riki + ketik YA di skrip pembungkusnya.)
--
-- Alasan: CHECK bookings_location_required (migrasi 0032, NOT VALID)
-- ditegakkan pada SETIAP UPDATE baris — dua pesanan yang masih
-- pending (0003, 0010) ikut MEMBEKU seperti 0013–0016 dulu (tidak
-- bisa Terima/Tolak/Batal dari aplikasi, PostgrestException 23514),
-- dan VALIDATE CONSTRAINT tidak bisa jalan selama keenamnya masih
-- ada (skrip run-validate-0032.sh menolak + menampilkan kodenya).
--
-- Data terverifikasi dari cloud (pemeriksaan 11 Des 2026 12:58 WIB):
--   0002 — rejected, snapshot 4 karakter
--   0003 — pending, snapshot kosong (0 karakter)
--   0007 — rejected, snapshot kosong (0 karakter)
--   0009 — cancelled, snapshot 4 karakter
--   0010 — pending, snapshot 4 karakter
--   0012 — rejected, snapshot "p" (1 karakter)
--   Masing-masing punya SATU payment. complaints = 0, commissions = 0.
--   Semuanya dibuat 10–11 Des 2026, sebelum migrasi 0032 ada.
--   Keenamnya pesanan uji — sama seperti 0013–0017 yang sudah
--   dihapus atas persetujuan Riki 11 Des 12:44–12:57 WIB.
--
-- IDENTITAS: UUID keenam pesanan tidak sempat dibaca dari cloud saat
-- skrip ini disiapkan (endpoint query read-only ditolak di sesi
-- persiapan), jadi skrip ini mengunci identitas lewat kode akhir
-- (4 digit) + status + PANJANG alamat persis + jumlah payment.
-- Pengaman di bawah menggagalkan transaksi bila salah satu dari
-- keenam itu berbeda — skrip ini TIDAK AKAN menghapus pesanan lain,
-- dan TIDAK AKAN jalan bila datanya sudah berubah. Pratinjau di
-- run-cleanup-*.sh menampilkan kode lengkap (termasuk tanggal)
-- sebelum meminta ketik YA, jadi Riki melihat dulu persis apa
-- yang akan dihapus.
--
-- Setelah file ini berhasil: jalankan bash supabase/run-validate-0032.sh
-- (langkah terpisah) — VALIDATE baru bisa jalan bila 0 pelanggar.

BEGIN;

DO $$
DECLARE
  n int;
  suffixes text[] := ARRAY['0002','0003','0007','0009','0010','0012'];
BEGIN
  -- Tepat 6 pesanan dengan keenam kode akhir itu — tidak ada yang
  -- hilang, tidak ada yang dobel (mis. kode sama di tanggal lain).
  SELECT count(*) INTO n FROM public.bookings
   WHERE right(booking_code, 4) = ANY (suffixes);
  IF n <> 6 THEN
    RAISE EXCEPTION 'pengaman gagal: jumlah pesanan berkode 0002/0003/0007/0009/0010/0012 bukan 6 (dapat %)', n;
  END IF;
  -- Keenamnya masih melanggar aturan 0032 (snapshot < 10 karakter,
  -- tanpa alamat tersimpan, tanpa pin) — bila salah satunya sudah
  -- beralamat / berpin, ia bukan pelanggar lagi: batalkan, jalankan
  -- VALIDATE saja.
  SELECT count(*) INTO n FROM public.bookings
   WHERE right(booking_code, 4) = ANY (suffixes)
     AND length(btrim(coalesce(address_snapshot, ''))) < 10
     AND address_id IS NULL
     AND (latitude IS NULL OR longitude IS NULL);
  IF n <> 6 THEN
    RAISE EXCEPTION 'pengaman gagal: jumlah pesanan pelanggar bukan 6 (dapat %) — mungkin ada yang sudah beralamat/berpin', n;
  END IF;
  -- Status tiap kode harus persis seperti yang terverifikasi di cloud.
  SELECT count(*) INTO n FROM public.bookings
   WHERE (right(booking_code, 4) = '0002' AND status <> 'rejected')
      OR (right(booking_code, 4) = '0003' AND status <> 'pending')
      OR (right(booking_code, 4) = '0007' AND status <> 'rejected')
      OR (right(booking_code, 4) = '0009' AND status <> 'cancelled')
      OR (right(booking_code, 4) = '0010' AND status <> 'pending')
      OR (right(booking_code, 4) = '0012' AND status <> 'rejected');
  IF n <> 0 THEN
    RAISE EXCEPTION 'pengaman gagal: ada pesanan yang statusnya berubah (dapat %)', n;
  END IF;
  -- Panjang alamat persis: 0002=4, 0003=0, 0007=0, 0009=4, 0010=4,
  -- 0012=1 — bila salah satunya berbeda, datanya sudah berubah.
  SELECT count(*) INTO n FROM public.bookings
   WHERE (right(booking_code, 4) = '0002' AND length(btrim(coalesce(address_snapshot, ''))) <> 4)
      OR (right(booking_code, 4) = '0003' AND length(btrim(coalesce(address_snapshot, ''))) <> 0)
      OR (right(booking_code, 4) = '0007' AND length(btrim(coalesce(address_snapshot, ''))) <> 0)
      OR (right(booking_code, 4) = '0009' AND length(btrim(coalesce(address_snapshot, ''))) <> 4)
      OR (right(booking_code, 4) = '0010' AND length(btrim(coalesce(address_snapshot, ''))) <> 4)
      OR (right(booking_code, 4) = '0012' AND length(btrim(coalesce(address_snapshot, ''))) <> 1);
  IF n <> 0 THEN
    RAISE EXCEPTION 'pengaman gagal: ada pesanan yang panjang alamatnya berubah (dapat %)', n;
  END IF;
  -- Tepat 6 payments, 1 per pesanan.
  SELECT count(*) INTO n FROM public.payments p
   JOIN public.bookings b ON b.id = p.booking_id
   WHERE right(b.booking_code, 4) = ANY (suffixes);
  IF n <> 6 THEN
    RAISE EXCEPTION 'pengaman gagal: jumlah payments bukan 6 (dapat %)', n;
  END IF;
  SELECT count(*) INTO n FROM public.bookings b
   WHERE right(b.booking_code, 4) = ANY (suffixes)
     AND (SELECT count(*) FROM public.payments p WHERE p.booking_id = b.id) <> 1;
  IF n <> 0 THEN
    RAISE EXCEPTION 'pengaman gagal: ada pesanan yang payments-nya bukan 1 (dapat %)', n;
  END IF;
  -- 0 complaints, 0 commissions untuk keenamnya.
  SELECT count(*) INTO n FROM public.complaints c
   JOIN public.bookings b ON b.id = c.booking_id
   WHERE right(b.booking_code, 4) = ANY (suffixes);
  IF n <> 0 THEN
    RAISE EXCEPTION 'pengaman gagal: ada complaint menempel (dapat %)', n;
  END IF;
  SELECT count(*) INTO n FROM public.commissions m
   JOIN public.bookings b ON b.id = m.booking_id
   WHERE right(b.booking_code, 4) = ANY (suffixes);
  IF n <> 0 THEN
    RAISE EXCEPTION 'pengaman gagal: ada commission menempel (dapat %)', n;
  END IF;
END $$;

-- 1) Hapus payments dulu (FK RESTRICT): 6 baris.
--    Subquery memakai filter pelanggar yang sama seperti pengaman,
--    supaya payment pesanan lain (kode sama di tanggal lain, bila
--    ada) tidak ikut terhapus.
DELETE FROM public.payments
 WHERE booking_id IN (
  SELECT id FROM public.bookings
   WHERE right(booking_code, 4) = ANY (ARRAY['0002','0003','0007','0009','0010','0012'])
     AND length(btrim(coalesce(address_snapshot, ''))) < 10
     AND address_id IS NULL
     AND (latitude IS NULL OR longitude IS NULL)
 );

-- 2) Hapus bookings. Yang ikut otomatis (FK): booking_status_history /
--    reviews / partner_live_locations CASCADE; notifications /
--    conversations / partner_emergency_alerts SET NULL.
DELETE FROM public.bookings
 WHERE right(booking_code, 4) = ANY (ARRAY['0002','0003','0007','0009','0010','0012'])
   AND length(btrim(coalesce(address_snapshot, ''))) < 10
   AND address_id IS NULL
   AND (latitude IS NULL OR longitude IS NULL);

COMMIT;

-- Verifikasi (kedua angka harus 0):
-- 1) tidak ada lagi pesanan berkode keenam itu;
-- 2) tidak ada payment yatim (payment yang booking-nya sudah hilang).
SELECT count(*) AS bookings_lama_tersisa FROM public.bookings
 WHERE right(booking_code, 4) IN ('0002','0003','0007','0009','0010','0012');
SELECT count(*) AS payments_yatim_tersisa FROM public.payments p
 WHERE NOT EXISTS (SELECT 1 FROM public.bookings b WHERE b.id = p.booking_id);
