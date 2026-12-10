-- Migrasi 0015: patokan rumah pelanggan di bookings.
-- Kolom `landmark` (teks, nullable, opsional): ditulis pelanggan saat
-- checkout untuk membantu mitra menemukan rumah ("Gang Melati No. 12,
-- sebelah warung Bu Ani, rumah cat hijau"). Nullable supaya pesanan lama
-- dan pesanan tanpa patokan tetap valid; tidak ada default.
-- Per 9 Des 2026 migrasi 0001-0014 sudah ada di cloud, jadi push ini
-- hanya menerapkan 0015.
alter table public.bookings add column if not exists landmark text;
