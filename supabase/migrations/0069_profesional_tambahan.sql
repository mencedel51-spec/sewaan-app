-- SEWAAN — Migrasi 0069: Sewa Profesional tambahan
-- (perintah Riki 17 Des 2026 02:54 WIB).
insert into public.services (category_id, slug, name, description, base_price, unit)
select c.id, v.slug, v.name, v.description, v.price, v.unit
  from public.categories c
  cross join (values
    ('servis-hp-dan-laptop-panggilan', 'Servis HP dan Laptop Panggilan', 'Servis HP dan laptop datang ke rumah.', 100000, 'pekerjaan'),
    ('jasa-ketik-dan-cetak-dokumen', 'Jasa Ketik dan Cetak Dokumen', 'Ketik dan cetak dokumen.', 20000, 'pekerjaan')
  ) as v(slug, name, description, price, unit)
 where c.name ilike '%profesional%'
   and not exists (
     select 1 from public.services s
      where s.category_id = c.id and s.name = v.name);
