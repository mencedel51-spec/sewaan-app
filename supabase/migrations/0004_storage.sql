-- ============================================================================
-- SEWAAN — Migrasi 0004: Storage buckets (privat) + kebijakan akses
-- Bucket:
--   partner_docs    PRIVAT — KTP/dokumen mitra. Hanya pemilik + admin.
--   avatars         PUBLIK (baca) — foto profil. Tulis hanya pemilik.
--   category_images PUBLIK (baca) — gambar kategori. Tulis hanya admin.
--   service_images  PUBLIK (baca) — foto layanan. Tulis mitra pemilik.
-- Akses file SELALU lewat signed URL (maks 1 jam) untuk bucket privat;
-- jangan pernah membagikan URL publik permanen untuk dokumen.
-- Di Supabase, skema storage sudah ada. Untuk pengujian lokal, skema
-- storage di-stub oleh supabase/tests/setup_auth_stub.sql.
-- ============================================================================

insert into storage.buckets (id, name, public)
values
  ('partner_docs', 'partner_docs', false),
  ('avatars', 'avatars', true),
  ('category_images', 'category_images', true),
  ('service_images', 'service_images', true)
on conflict (id) do nothing;

-- ---------- partner_docs: hanya pemilik + admin ----------
create policy "partner_docs_select" on storage.objects for select
  using (bucket_id = 'partner_docs'
    and (owner = auth.uid() or exists (
      select 1 from public.users where id = auth.uid() and role = 'admin')));
create policy "partner_docs_insert" on storage.objects for insert
  with check (bucket_id = 'partner_docs' and owner = auth.uid());
create policy "partner_docs_update" on storage.objects for update
  using (bucket_id = 'partner_docs'
    and (owner = auth.uid() or exists (
      select 1 from public.users where id = auth.uid() and role = 'admin')))
  with check (bucket_id = 'partner_docs'
    and (owner = auth.uid() or exists (
      select 1 from public.users where id = auth.uid() and role = 'admin')));
create policy "partner_docs_delete" on storage.objects for delete
  using (bucket_id = 'partner_docs'
    and (owner = auth.uid() or exists (
      select 1 from public.users where id = auth.uid() and role = 'admin')));

-- ---------- avatars: baca publik, tulis pemilik ----------
create policy "avatars_select" on storage.objects for select
  using (bucket_id = 'avatars');
create policy "avatars_insert" on storage.objects for insert
  with check (bucket_id = 'avatars' and owner = auth.uid());
create policy "avatars_update" on storage.objects for update
  using (bucket_id = 'avatars' and owner = auth.uid())
  with check (bucket_id = 'avatars' and owner = auth.uid());
create policy "avatars_delete" on storage.objects for delete
  using (bucket_id = 'avatars' and owner = auth.uid());

-- ---------- category_images: baca publik, tulis admin ----------
create policy "category_images_select" on storage.objects for select
  using (bucket_id = 'category_images');
create policy "category_images_write_admin" on storage.objects for all
  using (bucket_id = 'category_images' and exists (
    select 1 from public.users where id = auth.uid() and role = 'admin'))
  with check (bucket_id = 'category_images' and exists (
    select 1 from public.users where id = auth.uid() and role = 'admin'));

-- ---------- service_images: baca publik, tulis mitra pemilik ----------
create policy "service_images_select" on storage.objects for select
  using (bucket_id = 'service_images');
create policy "service_images_insert" on storage.objects for insert
  with check (bucket_id = 'service_images' and owner = auth.uid());
create policy "service_images_update" on storage.objects for update
  using (bucket_id = 'service_images' and owner = auth.uid())
  with check (bucket_id = 'service_images' and owner = auth.uid());
create policy "service_images_delete" on storage.objects for delete
  using (bucket_id = 'service_images' and owner = auth.uid());
