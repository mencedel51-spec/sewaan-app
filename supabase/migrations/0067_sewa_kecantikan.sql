-- SEWAAN — Migrasi 0067: Sewa Kecantikan
-- (perintah Riki 17 Des 2026 02:49 WIB).
insert into public.services (category_id, name, description, base_price, unit)
select c.id, v.name, v.description, v.price, v.unit
  from public.categories c
  cross join (values
    ('Makeup Acara', 'Makeup untuk acara dan hajatan.', 150000, 'orang'),
    ('Salon Muslimah Panggilan', 'Salon muslimah datang ke rumah.', 100000, 'sesi'),
    ('Henna Pengantin', 'Henna untuk pengantin.', 200000, 'orang'),
    ('Manicure dan Pedicure Panggilan', 'Perawatan kuku tangan dan kaki.', 75000, 'sesi'),
    ('Creambath dan Perawatan Rambut', 'Creambath dan perawatan rambut.', 75000, 'sesi')
  ) as v(name, description, price, unit)
 where c.name ilike '%kecantikan%'
   and not exists (
     select 1 from public.services s
      where s.category_id = c.id and s.name = v.name);
