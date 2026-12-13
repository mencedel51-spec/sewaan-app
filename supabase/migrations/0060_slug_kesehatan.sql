-- SEWAAN — Migrasi 0060: slug Kesehatan dibersihkan
-- (keluhan Riki 14 Des 2026 05:16 WIB). Nama dan urutan
-- rapian Riki tidak berubah, hanya slug 'Pijat/Urut'
-- menjadi 'kesehatan' bila slug itu belum dipakai.
update public.categories
set slug = 'kesehatan'
where slug = 'Pijat/Urut'
  and not exists (
    select 1 from public.categories where slug = 'kesehatan'
  );
