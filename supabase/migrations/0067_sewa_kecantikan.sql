-- SEWAAN — Migrasi 0067: Sewa Kecantikan
-- (perintah Riki 17 Des 2026 02:49 WIB).
insert into public.services (category_id, slug, name, description, base_price, unit)
select c.id, v.slug, v.name, v.description, v.price, v.unit
  from public.categories c
  cross join (values
    ('makeup-acara', 'Makeup Acara', 'Makeup untuk acara dan hajatan.', 150000, 'orang'),
    ('salon-muslimah-panggilan', 'Salon Muslimah Panggilan', 'Salon muslimah datang ke rumah.', 100000, 'sesi'),
    ('henna-pengantin', 'Henna Pengantin', 'Henna untuk pengantin.', 200000, 'orang'),
    ('manicure-dan-pedicure-panggilan', 'Manicure dan Pedicure Panggilan', 'Perawatan kuku tangan dan kaki.', 75000, 'sesi'),
    ('creambath-dan-perawatan-rambut', 'Creambath dan Perawatan Rambut', 'Creambath dan perawatan rambut.', 75000, 'sesi')
  ) as v(slug, name, description, price, unit)
 where c.name ilike '%kecantikan%'
   and not exists (
     select 1 from public.services s
      where s.category_id = c.id and s.name = v.name);
