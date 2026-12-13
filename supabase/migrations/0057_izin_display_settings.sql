-- SEWAAN — Migrasi 0057: izin tabel display_settings
-- (keluhan Riki 14 Des 2026 02:47 WIB: permission denied).
-- RLS 0016 sudah benar, tetapi GRANT tabel untuk role
-- authenticated/anon belum ada sehingga PostgREST menolak
-- sebelum RLS sempat memeriksa admin.

grant select on public.display_settings to anon, authenticated;
grant insert, update on public.display_settings to authenticated;

alter table public.display_settings enable row level security;
drop policy if exists "display_settings_read_public"
  on public.display_settings;
create policy "display_settings_read_public"
  on public.display_settings for select using (true);
drop policy if exists "display_settings_write_admin"
  on public.display_settings;
create policy "display_settings_write_admin"
  on public.display_settings for all
  using (exists (
    select 1 from public.users
    where id = auth.uid() and role = 'admin'))
  with check (exists (
    select 1 from public.users
    where id = auth.uid() and role = 'admin'));
