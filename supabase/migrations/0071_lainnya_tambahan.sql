-- SEWAAN — Migrasi 0071: Sewa Lainnya tambahan
-- (perintah Riki 17 Des 2026 02:57 WIB).
insert into public.services (category_id, slug, name, description, base_price, unit)
select c.id, v.slug, v.name, v.description, v.price, v.unit
  from public.categories c
  cross join (values
    ('tukang-sumur-dan-pompa-air', 'Tukang Sumur dan Pompa Air', 'Sumur dan pompa air.', 150000, 'pekerjaan'),
    ('jasa-angkut-sampah-dan-barang-bekas', 'Jasa Angkut Sampah dan Barang Bekas', 'Angkut sampah dan barang bekas.', 100000, 'pekerjaan')
  ) as v(slug, name, description, price, unit)
 where c.name ilike '%lainnya%'
   and not exists (
     select 1 from public.services s
      where s.category_id = c.id and s.name = v.name);
