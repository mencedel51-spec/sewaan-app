-- SEWAAN — Migrasi 0051: layanan Kurir Laundry Antar Jemput
-- (perintah Riki 12 Des 2026 19:46 WIB).
--
-- Kategori 'Kurir' sudah ditambah Riki via admin (aktif), tetapi
-- belum ada layanan di dalamnya sehingga tidak tampil. Slug
-- kategori saat ini 'Laundry' (aneh) — diperbaiki jadi 'kurir'
-- bila belum dipakai kategori lain. Layanan kurir dibuat aktif,
-- patokan awal Rp10.000 per tugas (bisa diubah admin; tarif
-- bayar = tarif mitra sendiri). Terhubung alur laundry: kurir
-- mengambil tugas di halaman Laundry Antar Jemput MITRA.

update public.categories
set slug = 'kurir'
where name = 'Kurir'
  and slug <> 'kurir'
  and not exists (
    select 1 from public.categories c2
    where c2.slug = 'kurir' and c2.id <> categories.id
  );

insert into public.services (
  category_id, name, slug, description, unit,
  base_price, is_active
)
select
  c.id,
  'Kurir Laundry Antar Jemput',
  'kurir-laundry-antar-jemput',
  'Jemput kantong laundry berlabel dari rumah pelanggan ke mitra '
  || 'laundry, lalu antar kembali pakaian bersih. Upah cair per '
  || 'tugas selesai, utuh tanpa potongan.',
  'per tugas',
  10000,
  true
from public.categories c
where c.name = 'Kurir'
on conflict (category_id, slug) do update
set category_id = excluded.category_id,
    name = excluded.name,
    description = excluded.description,
    unit = excluded.unit,
    is_active = true;
