-- SEWAAN — Migrasi 0055: arsip layanan mitra (soft delete)
-- (keluhan lapangan Riki 13 Des 2026 20:31 WIB).
--
-- Layanan mitra yang sudah punya pesanan tidak bisa dihapus
-- keras (foreign key bookings). Sekarang diarsipkan:
-- archived_at terisi + is_available=false, hilang dari daftar
-- aktif mitra dan pelanggan, riwayat pesanan tetap aman.

alter table public.partner_services
  add column if not exists archived_at timestamptz;
