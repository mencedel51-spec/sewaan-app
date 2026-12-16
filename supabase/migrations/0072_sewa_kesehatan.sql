-- SEWAAN — Migrasi 0072: Sewa Kesehatan (3 layanan)
-- (koreksi Riki 17 Des 2026 03:00 WIB: hanya 3 dari saran
-- terakhir). Perawat/Fisioterapi/Pendamping/Kerokan/Gizi
-- TIDAK ditambah.
insert into public.services (category_id, slug, name, description, base_price, unit)
select c.id, v.slug, v.name, v.description, v.price, v.unit
  from public.categories c
  cross join (values
    ('senam-dan-yoga-panggilan', 'Senam dan Yoga Panggilan', 'Instruktur senam/yoga ke rumah.', 100000, 'sesi'),
    ('antar-jemput-pasien', 'Antar Jemput Pasien', 'Antar jemput pasien berobat.', 50000, 'perjalanan'),
    ('sewa-alat-kesehatan', 'Sewa Alat Kesehatan', 'Kursi roda, tongkat, tabung oksigen.', 50000, 'hari')
  ) as v(slug, name, description, price, unit)
 where c.name ilike '%kesehatan%'
   and not exists (
     select 1 from public.services s
      where s.category_id = c.id and s.name = v.name);
