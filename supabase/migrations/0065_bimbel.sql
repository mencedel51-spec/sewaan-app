-- SEWAAN — Migrasi 0065: Bimbel Persiapan Ujian
-- (perintah Riki 17 Des 2026 02:45 WIB). Les Bahasa Inggris
-- sudah tercakup Les Privat, tidak ditambah.
insert into public.services (category_id, slug, name, description, base_price, unit)
select c.id, 'bimbel-persiapan-ujian', 'Bimbel Persiapan Ujian',
       'Bimbingan belajar persiapan ujian sekolah.',
       50000, 'jam'
  from public.categories c
 where c.name ilike '%pendidikan%'
   and not exists (
     select 1 from public.services s
      where s.category_id = c.id
        and s.name ilike 'Bimbel%');
