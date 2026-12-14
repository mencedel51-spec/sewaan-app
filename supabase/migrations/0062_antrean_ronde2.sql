-- SEWAAN — Migrasi 0062: antrean fitur ronde 2
-- (perintah Riki 14 Des 2026 22:49 WIB).
alter table public.bookings
  add column if not exists recipient_name text,
  add column if not exists recipient_address text,
  add column if not exists recipient_phone text,
  add column if not exists scheduled_at timestamptz,
  add column if not exists routine_weekly boolean not null default false,
  add column if not exists cancel_reason text,
  add column if not exists work_mode text;
alter table public.partner_profiles
  add column if not exists work_hours text,
  add column if not exists gallery_urls text[] not null default '{}';
