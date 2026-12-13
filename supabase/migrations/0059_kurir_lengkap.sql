-- SEWAAN — Migrasi 0059: lengkapi kategori Kurir
-- (perintah Riki 14 Des 2026 05:03 WIB). Hanya menambah yang
-- belum ada; rapian kategori Riki lainnya tidak ditimpa.
-- Patokan admin, bisa diubah.

insert into public.categories
  (parent_id, name, slug, description, icon, sort_order, is_active)
select c.id, v.name, v.slug, v.description, v.icon, v.sort_order, true
from public.categories c
join (values
  ('Layanan Antar Jemput', 'layanan-antar-jemput',
   'Antar jemput orang atau barang.', 'directions_car', 30),
  ('Pengiriman', 'pengiriman',
   'Kirim paket dan barang.', 'local_shipping', 31),
  ('Kurir Laundry', 'kurir-laundry',
   'Jemput dan antar laundry.', 'local_laundry_service', 32),
  ('Ambil Obat', 'ambil-obat',
   'Ambilkan obat di apotek.', 'medication', 33),
  ('Belanja Pasar dan Titip Beli', 'belanja-pasar-titip-beli',
   'Dibelanjakan ke pasar atau titip beli.', 'shopping_basket', 34),
  ('Antar Dokumen', 'antar-dokumen',
   'Antar dokumen dengan aman.', 'description', 35),
  ('Servis Elektronik Kecil Antar Jemput', 'servis-elektronik-antar-jemput',
   'Elektronik kecil dijemput, diservis, diantar kembali.', 'build', 36)
) as v(name, slug, description, icon, sort_order)
  on c.name ilike 'kurir'
on conflict (slug) do nothing;

insert into public.services
  (category_id, name, slug, description, unit, base_price, is_active)
values
  ((select id from public.categories where slug = 'layanan-antar-jemput'),
   'Layanan Antar Jemput', 'layanan-antar-jemput',
   'Antar jemput orang atau barang.', 'per perjalanan', 15000, true),
  ((select id from public.categories where slug = 'pengiriman'),
   'Pengiriman', 'pengiriman',
   'Kirim paket dan barang.', 'per tugas', 15000, true),
  ((select id from public.categories where slug = 'kurir-laundry'),
   'Kurir Laundry', 'kurir-laundry',
   'Jemput dan antar laundry.', 'per tugas', 10000, true),
  ((select id from public.categories where slug = 'ambil-obat'),
   'Ambil Obat', 'ambil-obat',
   'Ambilkan obat di apotek.', 'per tugas', 15000, true),
  ((select id from public.categories where slug = 'belanja-pasar-titip-beli'),
   'Belanja Pasar dan Titip Beli', 'belanja-pasar-titip-beli',
   'Dibelanjakan ke pasar atau titip beli.', 'per tugas', 15000, true),
  ((select id from public.categories where slug = 'antar-dokumen'),
   'Antar Dokumen', 'antar-dokumen',
   'Antar dokumen dengan aman.', 'per tugas', 15000, true),
  ((select id from public.categories where slug = 'servis-elektronik-antar-jemput'),
   'Servis Elektronik Kecil Antar Jemput', 'servis-elektronik-antar-jemput',
   'Elektronik kecil dijemput, diservis, diantar kembali.',
   'per tugas', 25000, true)
on conflict (category_id, slug) do nothing;
