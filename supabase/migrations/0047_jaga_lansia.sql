-- SEWAAN — Migrasi 0047: layanan Jaga Lansia
-- (perintah Riki 12 Des 2026 14:33 WIB). Data server saja —
-- TIDAK perlu unduh APK. Harga patokan default Rp150.000/hari,
-- bisa diubah admin.

insert into public.categories
  (parent_id, name, slug, description, icon, sort_order, is_active)
select c.id, v.name, v.slug, v.description, v.icon, v.sort_order, true
from public.categories c
join (values
  ('rumah-tangga', 'Jaga Lansia', 'jaga-lansia',
   'Menemani dan membantu kebutuhan harian lansia di rumah.',
   'elderly', 12)
) as v(parent_slug, name, slug, description, icon, sort_order)
  on c.slug = v.parent_slug
on conflict (slug) do nothing;

insert into public.services
  (category_id, name, slug, description, unit, base_price, is_active)
values
  ((select id from public.categories where slug = 'jaga-lansia'),
   'Jaga Lansia', 'jaga-lansia',
   'Menemani dan membantu kebutuhan harian lansia di rumah.',
   'per hari', 150000, true)
on conflict (category_id, slug) do nothing;
