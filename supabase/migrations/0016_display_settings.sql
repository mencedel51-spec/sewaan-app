-- Migrasi 0016: Pengaturan Tampilan (admin) -- banner Beranda, pengumuman,
-- dan gambar banner. Satu baris (id = 1) dibaca aplikasi pelanggan/mitra
-- saat Beranda dibuka; cache lokal di aplikasi hanya cadangan saat offline.
-- Warna dasar dan logo utama TETAP dari kode -- tabel ini TIDAK menyimpan
-- warna/logo, hanya teks banner/tombol, pengumuman, dan URL gambar banner.
-- Per 9 Des 2026 migrasi 0001-0015 sudah ada di cloud, jadi push ini
-- hanya menerapkan 0016.
create table if not exists public.display_settings (
  id int primary key check (id = 1),
  banner_title text not null default 'Satu aplikasi, semua kebutuhan.',
  banner_button_label text not null default 'Ayu jiihh.., sewa sekarang!',
  announcement text,
  banner_image_url text,
  updated_at timestamptz not null default now(),
  updated_by uuid
);
insert into public.display_settings (id) values (1)
on conflict (id) do nothing;
alter table public.display_settings enable row level security;
drop policy if exists "display_settings_read_public" on public.display_settings;
create policy "display_settings_read_public" on public.display_settings
  for select using (true);
drop policy if exists "display_settings_write_admin" on public.display_settings;
create policy "display_settings_write_admin" on public.display_settings
  for all
  using (exists (select 1 from public.users where id = auth.uid() and role = 'admin'))
  with check (exists (select 1 from public.users where id = auth.uid() and role = 'admin'));
-- Bucket gambar banner (baca publik, tulis admin saja) -- pola sama seperti
-- category_images di 0004_storage.sql.
insert into storage.buckets (id, name, public)
values ('banner_images', 'banner_images', true)
on conflict (id) do nothing;
drop policy if exists "banner_images_read_public" on storage.objects;
create policy "banner_images_read_public" on storage.objects
  for select using (bucket_id = 'banner_images');
drop policy if exists "banner_images_write_admin" on storage.objects;
create policy "banner_images_write_admin" on storage.objects
  for all
  using (bucket_id = 'banner_images' and exists (select 1 from public.users where id = auth.uid() and role = 'admin'))
  with check (bucket_id = 'banner_images' and exists (select 1 from public.users where id = auth.uid() and role = 'admin'));
