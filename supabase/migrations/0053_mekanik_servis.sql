-- SEWAAN — Migrasi 0053: Mekanik Servis Motor/Mobil Siap Datang
-- (perintah Riki 13 Des 2026 08:25 WIB).
--
-- Cuci Motor -> 'Mekanik Servis Motor Siap Datang' patokan awal
-- Rp50.000 per servis. Cuci Mobil -> 'Mekanik Servis Mobil Siap
-- Datang' patokan awal Rp150.000 per servis. Baris sama, id
-- tetap (pesanan lama aman), slug diperbarui. Patokan bisa
-- diubah admin; tarif bayar = tarif mitra sendiri.

update public.services
set name = 'Mekanik Servis Motor Siap Datang',
    slug = 'mekanik-servis-motor',
    description = 'Mekanik datang ke rumah Anda: servis ringan, '
      || 'ganti oli, tambal ban, dan cek aki motor.',
    unit = 'per servis',
    base_price = 50000,
    is_active = true
where slug = 'cuci-motor';

update public.services
set name = 'Mekanik Servis Mobil Siap Datang',
    slug = 'mekanik-servis-mobil',
    description = 'Mekanik datang ke rumah Anda: servis ringan, '
      || 'ganti oli, tambal ban, dan cek aki mobil.',
    unit = 'per servis',
    base_price = 150000,
    is_active = true
where slug = 'cuci-mobil';

update public.categories
set description = 'Mekanik servis motor dan mobil siap datang '
  || 'ke rumah Anda.'
where lower(name) like '%otomotif%';
