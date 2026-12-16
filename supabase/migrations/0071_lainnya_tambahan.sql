-- SEWAAN — Migrasi 0071: Sewa Lainnya tambahan
-- (perintah Riki 17 Des 2026 02:57 WIB).
insert into public.services (category_id, name, description, base_price, unit)
select c.id, v.name, v.description, v.price, v.unit
  from public.categories c
  cross join (values
    ('Tukang Sumur dan Pompa Air', 'Sumur dan pompa air.', 150000, 'pekerjaan'),
    ('Jasa Angkut Sampah dan Barang Bekas', 'Angkut sampah dan barang bekas.', 100000, 'pekerjaan')
  ) as v(name, description, price, unit)
 where c.name ilike '%lainnya%'
   and not exists (
     select 1 from public.services s
      where s.category_id = c.id and s.name = v.name);
