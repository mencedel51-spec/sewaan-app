-- 0012_booking_offline_partner.sql
-- SEWAAN -- izinkan pemesanan ke mitra terverifikasi yang sedang offline.
--
-- MASALAH (laporan pemilik, 9 Des 2026 01:32 WIB): pesanan Urut/Pijit
-- Rp75.000 gagal di Checkout (Tunai & Transfer Bank Manual) dengan
-- PostgrestException 42501: new row violates row-level security policy
-- for table "bookings".
--
-- PENYEBAB (dibuktikan dari cloud, read-only): policy bookings_insert
-- (0002, dipertahankan 0008 lewat view partner_profiles_public)
-- mensyaratkan mitra is_online = true saat INSERT. Mitra layanan Rp75.000
-- (partner_id 5f5acc6c-f717-4637-8e09-c9851d427807) terverifikasi -- ia
-- muncul di partner_profiles_public, yang hanya berisi mitra verified --
-- TETAPI is_online = false (diperiksa 9 Des 2026 01:41 WIB). Semua syarat
-- lain terpenuhi: customer_id = auth.uid(), status = 'pending', layanan
-- tersedia & tidak dihapus, dan partner_service cocok dengan partner. Jadi
-- satu-satunya syarat WITH CHECK yang gagal adalah is_online.
-- Sementara itu partner_services_select hanya mensyaratkan mitra
-- terverifikasi (tanpa is_online), sehingga layanan mitra offline tetap
-- tampil, bisa masuk Checkout, dan baru gagal saat INSERT -- dengan pesan
-- RLS yang samar. Pemesanan bersifat terjadwal (scheduled_at) dan berstatus
-- 'pending' untuk dikonfirmasi mitra; kehadiran online pada saat memesan
-- bukan syarat kepercayaan. Status online mitra tetap ditampilkan di
-- aplikasi konsumen; hanya saja tidak lagi memblokir pemesanan.
--
-- PERBAIKAN: hapus syarat is_online dari WITH CHECK bookings_insert.
-- Syarat yang TETAP berlaku (tidak dilonggarkan): hanya pemilik pesanan
-- yang bisa insert sebagai dirinya sendiri (customer_id = auth.uid()),
-- status harus 'pending', mitra harus terverifikasi (via view
-- partner_profiles_public, yang hanya berisi mitra verified), layanan
-- harus tersedia, tidak dihapus, dan cocok dengan mitra. Bukan
-- "buka untuk semua".
--
-- CATATAN: file ini TIDAK mengubah 0001-0011 atau seed.sql. Terapkan hanya
-- lewat script run-push-0012-booking-online.sh (owner-run, meminta kata
-- sandi database). Jangan push dari Codespace tanpa persetujuan pemilik.

drop policy if exists bookings_insert on public.bookings;

create policy bookings_insert on public.bookings
  for insert
  with check (
    customer_id = auth.uid()
    and status = 'pending'
    and exists (
      select 1
      from public.partner_profiles_public v
      where v.id = partner_id
    )
    and exists (
      select 1
      from public.partner_services ps
      where ps.id = partner_service_id
        and ps.partner_id = partner_id
        and ps.is_available
        and ps.deleted_at is null
    )
  );
