-- SEWAAN — Migrasi 0066: Sewa Kebutuhan Harian
-- (perintah Riki 17 Des 2026 02:47 WIB). Sewa Gerobak
-- TIDAK ditambah.
insert into public.services (category_id, slug, name, description, base_price, unit)
select c.id, v.slug, v.name, v.description, v.price, 'hari'
  from public.categories c
  cross join (values
    ('sewa-tenda-dan-kursi', 'Sewa Tenda dan Kursi', 'Tenda dan kursi untuk acara.', 200000),
    ('sewa-sound-system', 'Sewa Sound System', 'Sound system untuk acara.', 300000),
    ('sewa-perlengkapan-hajatan', 'Sewa Perlengkapan Hajatan', 'Piring, gelas, alat masak besar.', 150000),
    ('sewa-mainan-dan-perlengkapan-bayi', 'Sewa Mainan dan Perlengkapan Bayi', 'Mainan dan perlengkapan bayi.', 50000)
  ) as v(slug, name, description, price)
 where c.name ilike '%kebutuhan harian%'
   and not exists (
     select 1 from public.services s
      where s.category_id = c.id and s.name = v.name);
