-- SEWAAN — Migrasi 0058: isi kategori Kebutuhan Harian
-- (perintah Riki 14 Des 2026 05:00 WIB). Patokan admin.

insert into public.categories
  (parent_id, name, slug, description, icon, sort_order, is_active)
select c.id, v.name, v.slug, v.description, v.icon, v.sort_order, true
from public.categories c
join (values
  ('Belanja Pasar dan Titip Beli', 'belanja-pasar-titip-beli',
   'Dibelanjakan ke pasar atau titip beli kebutuhan.', 'shopping_basket', 20),
  ('Antar Obat dan Dokumen', 'antar-obat-dokumen',
   'Antar obat atau dokumen dengan aman.', 'medication', 21),
  ('Antar Jemput Anak Sekolah', 'antar-jemput-anak-sekolah',
   'Antar jemput anak sekolah dengan aman.', 'school', 23)
) as v(name, slug, description, icon, sort_order)
  on c.name ilike '%kebutuhan harian%'
on conflict (slug) do nothing;

insert into public.services
  (category_id, name, slug, description, unit, base_price, is_active)
values
  ((select id from public.categories where slug = 'belanja-pasar-titip-beli'),
   'Belanja Pasar dan Titip Beli', 'belanja-pasar-titip-beli',
   'Dibelanjakan ke pasar atau titip beli kebutuhan.',
   'per tugas', 15000, true),
  ((select id from public.categories where slug = 'antar-obat-dokumen'),
   'Antar Obat dan Dokumen', 'antar-obat-dokumen',
   'Antar obat atau dokumen dengan aman.',
   'per tugas', 15000, true),
  ((select id from public.categories where slug = 'antar-jemput-anak-sekolah'),
   'Antar Jemput Anak Sekolah', 'antar-jemput-anak-sekolah',
   'Antar jemput anak sekolah dengan aman.',
   'per perjalanan', 15000, true)
on conflict (category_id, slug) do nothing;

-- Koreksi Riki 14 Des 2026 05:01 WIB: galon/gas dibatalkan,
-- sudah banyak warung dekat rumah warga. Nonaktifkan bila
-- sempat terbuat.
update public.services set is_active = false
where slug = 'isi-ulang-galon-gas';
update public.categories set is_active = false
where slug = 'isi-ulang-galon-gas';
