-- SEWAAN — Migrasi 0072: Sewa Kesehatan
-- (perintah Riki 17 Des 2026 02:59 WIB). Konsultasi Gizi
-- TIDAK ditambah.
insert into public.services (category_id, name, description, base_price, unit)
select c.id, v.name, v.description, v.price, v.unit
  from public.categories c
  cross join (values
    ('Perawat Panggilan', 'Perawat datang ke rumah. Mitra wajib bukti latar belakang kesehatan saat verifikasi.', 150000, 'kunjungan'),
    ('Fisioterapi Panggilan', 'Fisioterapi di rumah. Mitra wajib bukti latar belakang kesehatan saat verifikasi.', 150000, 'sesi'),
    ('Pendamping Lansia dan Cek Kesehatan', 'Dampingi lansia dan cek kesehatan dasar.', 100000, 'kunjungan'),
    ('Terapi Kerokan dan Pijat Refleksi', 'Kerokan dan pijat refleksi.', 75000, 'sesi'),
    ('Senam dan Yoga Panggilan', 'Instruktur senam/yoga ke rumah.', 100000, 'sesi'),
    ('Antar Jemput Pasien', 'Antar jemput pasien berobat.', 50000, 'perjalanan'),
    ('Sewa Alat Kesehatan', 'Kursi roda, tongkat, tabung oksigen.', 50000, 'hari')
  ) as v(name, description, price, unit)
 where c.name ilike '%kesehatan%'
   and not exists (
     select 1 from public.services s
      where s.category_id = c.id and s.name = v.name);
