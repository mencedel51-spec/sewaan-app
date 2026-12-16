-- SEWAAN — Migrasi 0068: Sewa Profesional
-- (perintah Riki 17 Des 2026 02:52 WIB). Dekorasi Hajatan
-- TIDAK ditambah (satu paket perlengkapan hajatan).
insert into public.services (category_id, slug, name, description, base_price, unit)
select c.id, v.slug, v.name, v.description, v.price, v.unit
  from public.categories c
  cross join (values
    ('fotografer-acara', 'Fotografer Acara', 'Foto acara dan hajatan.', 500000, 'acara'),
    ('desain-grafis-dan-cetak-undangan', 'Desain Grafis dan Cetak Undangan', 'Desain dan cetak undangan.', 200000, 'pekerjaan'),
    ('bantu-urus-surat', 'Bantu Urus Surat', 'Bantu urus KTP, KK, administrasi warga.', 100000, 'pekerjaan'),
    ('video-dan-dokumentasi-acara', 'Video dan Dokumentasi Acara', 'Video dokumentasi acara.', 500000, 'acara')
  ) as v(slug, name, description, price, unit)
 where c.name ilike '%profesional%'
   and not exists (
     select 1 from public.services s
      where s.category_id = c.id and s.name = v.name);
