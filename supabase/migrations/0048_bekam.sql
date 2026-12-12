-- SEWAAN — Migrasi 0048: layanan Bekam
-- (perintah Riki 12 Des 2026 14:57 WIB). Data server saja —
-- TIDAK perlu unduh APK. Harga patokan default Rp100.000/sesi,
-- bisa diubah admin. Menyentuh badan seperti Urut/Pijit:
-- pencocokan gender aktif (gender_match_required).

insert into public.categories
  (parent_id, name, slug, description, icon, sort_order, is_active)
select c.id, v.name, v.slug, v.description, v.icon, v.sort_order, true
from public.categories c
join (values
  ('kecantikan', 'Bekam', 'bekam',
   'Terapi bekam panggilan ke rumah dengan peralatan steril.',
   'healing', 13)
) as v(parent_slug, name, slug, description, icon, sort_order)
  on c.slug = v.parent_slug
on conflict (slug) do nothing;

insert into public.services
  (category_id, name, slug, description, unit, base_price,
   is_active, gender_match_required)
values
  ((select id from public.categories where slug = 'bekam'),
   'Bekam', 'bekam',
   'Terapi bekam panggilan ke rumah dengan peralatan steril.',
   'per sesi', 100000, true, true)
on conflict (category_id, slug) do nothing;

update public.services
set gender_match_required = true
where slug = 'bekam';
