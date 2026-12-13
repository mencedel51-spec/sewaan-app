-- SEWAAN — Migrasi 0054: chip subkategori ikut nama layanan baru
-- (screenshot Riki 13 Des 2026 08:58 WIB).
--
-- Chip filter adalah subkategori di database bernama lama
-- 'Cuci Motor'/'Cuci Mobil'/'Setrika'. Diganti mengikuti nama
-- layanan terkini. Id tetap, pesanan lama aman.

update public.categories
set name = 'Mekanik Servis Motor'
where lower(name) = 'cuci motor';

update public.categories
set name = 'Mekanik Servis Mobil'
where lower(name) = 'cuci mobil';

update public.categories
set name = 'MC Acara'
where lower(name) = 'setrika';
