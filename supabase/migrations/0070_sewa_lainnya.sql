-- SEWAAN — Migrasi 0070: Sewa Lainnya
-- (perintah Riki 17 Des 2026 02:56 WIB). Tukang Kayu dan
-- Mebel TIDAK ditambah.
insert into public.services (category_id, slug, name, description, base_price, unit)
select c.id, v.slug, v.name, v.description, v.price, v.unit
  from public.categories c
  cross join (values
    ('tukang-cat-rumah', 'Tukang Cat Rumah', 'Cat rumah dan bangunan.', 150000, 'hari'),
    ('tukang-las-dan-besi', 'Tukang Las dan Besi', 'Las dan pekerjaan besi.', 150000, 'hari'),
    ('jasa-pindahan-rumah', 'Jasa Pindahan Rumah', 'Bantu pindahan rumah.', 300000, 'pekerjaan'),
    ('tukang-kebun-dan-tebang-pohon', 'Tukang Kebun dan Tebang Pohon', 'Rawat kebun dan tebang pohon.', 150000, 'hari')
  ) as v(slug, name, description, price, unit)
 where c.name ilike '%lainnya%'
   and not exists (
     select 1 from public.services s
      where s.category_id = c.id and s.name = v.name);
