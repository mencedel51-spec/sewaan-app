-- SEWAAN — Migrasi 0046: dua layanan baru katalog
-- (perintah Riki 12 Des 2026 14:18 WIB). Data server saja —
-- TIDAK perlu unduh APK lagi. Kategori Kebutuhan Harian.
-- Harga patokan bisa diubah admin sesudahnya.

insert into public.categories
  (parent_id, name, slug, description, icon, sort_order, is_active)
select c.id, v.name, v.slug, v.description, v.icon, v.sort_order, true
from public.categories c
join (values
  ('kebutuhan-harian', 'Ngantri Obat', 'ngantri-obat',
   'Bantu antre obat di apotek, pembelian dan pengambilan resep.',
   'medication', 10),
  ('kebutuhan-harian', 'Disuruh Apa Aja', 'disuruh-apa-aja',
   'Bantuan tugas harian, belanja, titip, dan lainnya sesuai permintaan.',
   'task_alt', 11)
) as v(parent_slug, name, slug, description, icon, sort_order)
  on c.slug = v.parent_slug
on conflict (slug) do nothing;

insert into public.services
  (category_id, name, slug, description, unit, base_price, is_active)
values
  ((select id from public.categories where slug = 'ngantri-obat'),
   'Ngantri Obat', 'ngantri-obat',
   'Bantu antre obat di apotek, pembelian dan pengambilan resep.',
   'per antrian', 25000, true),
  ((select id from public.categories where slug = 'disuruh-apa-aja'),
   'Disuruh Apa Aja', 'disuruh-apa-aja',
   'Bantuan tugas harian, belanja, titip, dan lainnya sesuai permintaan.',
   'per tugas', 20000, true)
on conflict (category_id, slug) do nothing;
