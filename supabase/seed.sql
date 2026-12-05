-- ============================================================================
-- SEWAAN — Seed: 11 kategori awal + contoh subkategori
-- Sumber: SEWAAN-PHASE-01 §4.3
-- Jalankan SETELAH migrasi 0001–0004:
--   supabase db push && psql "$DATABASE_URL" -f supabase/seed.sql
-- Idempotent: ON CONFLICT (slug) DO NOTHING.
-- ============================================================================

insert into categories (name, slug, description, icon, sort_order, is_active)
values
  ('Rumah Tangga', 'rumah-tangga',
   'Asisten rumah tangga, setrika, masak, dan jaga anak.',
   'home', 1, true),
  ('Cleaning Service', 'cleaning-service',
   'Bersih rumah, cuci sofa, bersih kantor, dan cuci AC.',
   'cleaning_services', 2, true),
  ('Teknisi & Perbaikan', 'teknisi-perbaikan',
   'Listrik, pipa ledeng, tukang kayu, dan servis elektronik.',
   'build', 3, true),
  ('Otomotif', 'otomotif',
   'Cuci motor/mobil, servis ringan, ganti oli, dan tambal ban.',
   'directions_car', 4, true),
  ('Kecantikan', 'kecantikan',
   'Makeup, potong rambut, manicure/pedicure, dan pijat.',
   'spa', 5, true),
  ('Pendidikan', 'pendidikan',
   'Les privat, les mengaji, kursus bahasa, dan bimbel.',
   'school', 6, true),
  ('Pengiriman', 'pengiriman',
   'Antar paket, antar dokumen, dan antar makanan.',
   'local_shipping', 7, true),
  ('Jasa Angkut', 'jasa-angkut',
   'Pindahan rumah, angkut barang, dan sewa pickup.',
   'move_to_inbox', 8, true),
  ('Kebutuhan Harian', 'kebutuhan-harian',
   'Belanja harian, antar jemput, dan titip barang.',
   'shopping_basket', 9, true),
  ('Jasa Profesional', 'jasa-profesional',
   'Fotografer, desain grafis, dan konsultan.',
   'work', 10, true),
  ('Lainnya', 'lainnya',
   'Jasa lain yang belum masuk kategori di atas.',
   'more_horiz', 11, true)
on conflict (slug) do nothing;

-- Contoh subkategori (admin boleh menambah/mengubah lewat dashboard).
insert into categories (parent_id, name, slug, description, icon, sort_order, is_active)
select c.id, v.name, v.slug, v.description, v.icon, v.sort_order, true
from categories c
join (values
  ('rumah-tangga', 'ART Harian', 'art-harian', 'Asisten rumah tangga harian.', 'person', 1),
  ('rumah-tangga', 'Setrika', 'setrika', 'Setrika pakaian di rumah Anda.', 'iron', 2),
  ('cleaning-service', 'Bersih Rumah', 'bersih-rumah', 'Pembersihan rumah menyeluruh.', 'cleaning_services', 1),
  ('cleaning-service', 'Cuci AC', 'cuci-ac', 'Cuci dan servis AC.', 'ac_unit', 2),
  ('teknisi-perbaikan', 'Listrik', 'listrik', 'Perbaikan instalasi listrik.', 'electrical_services', 1),
  ('teknisi-perbaikan', 'Servis Elektronik', 'servis-elektronik', 'Servis TV, kulkas, dan elektronik lain.', 'tv', 2),
  ('otomotif', 'Cuci Motor', 'cuci-motor', 'Cuci motor sampai bersih.', 'two_wheeler', 1),
  ('otomotif', 'Cuci Mobil', 'cuci-mobil', 'Cuci mobil sampai bersih.', 'local_car_wash', 2),
  ('pendidikan', 'Les Privat', 'les-privat', 'Les privat semua mata pelajaran.', 'menu_book', 1),
  ('pendidikan', 'Les Mengaji', 'les-mengaji', 'Les mengaji untuk anak dan dewasa.', 'book', 2)
) as v(parent_slug, name, slug, description, icon, sort_order)
  on c.slug = v.parent_slug
on conflict (slug) do nothing;

-- ============================================================================
-- AKUN ADMIN AWAL — PLACEHOLDER, TANPA PASSWORD ASLI.
-- ----------------------------------------------------------------------------
-- JANGAN menulis password di file ini. Akun admin pertama dibuat MANUAL
-- oleh pemilik (Riki) lewat salah satu cara berikut:
--   1. Supabase Dashboard > Authentication > Add user (email + password),
--      lalu jalankan (sebagai postgres / service role):
--        insert into public.users (id, role, full_name)
--        values ('<uuid-dari-auth>', 'admin', 'Admin SEWAAN');
--   2. Atau panggil Edge Function admin-set-role dari akun admin yang
--      sudah ada (bootstrap pertama tetap cara 1).
-- Setelah itu ganti password bawaan dan aktifkan MFA bila tersedia.
-- ============================================================================
-- CONTOH (JANGAN dijalankan apa adanya — ganti <uuid> dan JANGAN isi password):
-- insert into public.users (id, role, full_name)
-- values ('00000000-0000-0000-0000-000000000000', 'admin', 'Admin SEWAAN');
