-- SEWAAN — Migrasi 0025: foto depan rumah (Phase 21).
--
-- Pelanggan boleh melampirkan SATU foto tampak depan rumah saat
-- checkout (opsional). URL foto tersimpan di bookings.house_photo_url;
-- mitra pemilik pesanan melihatnya di detail pesanan.
--
-- Foto diunggah ke bucket publik booking_house_photos (pola yang sama
-- seperti kontrakan_photos di migrasi 0022: baca publik, tulis hanya
-- ke folder pengguna sendiri). Foto hanya bisa ditemukan lewat baris
-- bookings yang dilindungi RLS (pemilik pesanan + admin); nama file
-- memakai timestamp sehingga URL tidak bisa ditebak.

alter table public.bookings
  add column if not exists house_photo_url text;

-- ---------------------------------------------------------------------------
-- Bucket foto depan rumah (baca publik; tulis pemilik ke foldernya sendiri).
-- Pola bucket sama seperti kontrakan_photos di migrasi 0022.
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public)
values ('booking_house_photos', 'booking_house_photos', true)
on conflict (id) do nothing;

drop policy if exists "booking_house_photos_read_public" on storage.objects;
create policy "booking_house_photos_read_public" on storage.objects
  for select using (bucket_id = 'booking_house_photos');

drop policy if exists "booking_house_photos_write_own_folder" on storage.objects;
create policy "booking_house_photos_write_own_folder" on storage.objects
  for all
  using (
    bucket_id = 'booking_house_photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'booking_house_photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
