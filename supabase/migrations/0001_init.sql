-- ============================================================================
-- SEWAAN — Migrasi 0001: Skema awal (18 tabel)
-- Sumber: SEWAAN-PHASE-01 §4.4 (dokumen Phase 1, Revisi v1.1 Zero Budget)
-- Target: PostgreSQL 17 (Supabase). Diuji lokal pada PostgreSQL 16
--   (lihat supabase/tests/ — tidak ada sintaks khusus PG17 yang dipakai).
-- Aturan: JANGAN edit file ini setelah di-push. Perubahan = migrasi baru.
--
-- KOREKSI terhadap DDL Phase 1 (dicatat, bukan diam-diam):
--   C1. Extension "postgis" DIHAPUS dari migrasi ini. Phase 1 sudah
--       menyebutnya opsional; v1 memakai lat/lng numeric + Haversine
--       (di aplikasi / Edge Function). PostGIS hanya ditambahkan bila
--       Phase 10 memutuskan memakainya (migrasi baru).
--   C2. Phase 1 §2.6 menulis fcm_token "di tabel notifications" — yang
--       benar: kolom fcm_token ada di tabel users (sesuai DDL §4.4).
--       Tidak ada perubahan skema; hanya klarifikasi.
--   C5. Phase 1 §4.1 menulis "semua tabel punya updated_at" — tabel
--       append-only (booking_status_history, payment_events,
--       admin_activity_logs) dan service_areas memang TIDAK punya
--       updated_at, karena barisnya tidak pernah diubah. Klarifikasi.
-- ============================================================================

-- ============ 0. Extensions & ENUM ============
create extension if not exists "pgcrypto"; -- gen_random_uuid()

create type user_role as enum ('customer', 'partner', 'admin');
create type partner_verification as enum ('pending', 'verified', 'rejected');
create type booking_status as enum (
  'pending', 'accepted', 'rejected', 'cancelled',
  'on_the_way', 'in_progress', 'completed', 'disputed'
);
create type payment_method as enum ('cash', 'bank_transfer', 'e_wallet', 'qris', 'virtual_account', 'card');
create type payment_status as enum (
  'unpaid', 'pending', 'paid', 'failed', 'refunded', 'partially_refunded', 'expired'
);
create type complaint_status as enum ('open', 'in_review', 'resolved', 'rejected');
create type doc_type as enum ('ktp', 'selfie_ktp', 'kk', 'skck', 'sertifikat', 'lainnya');
create type doc_status as enum ('pending', 'approved', 'rejected');

-- Trigger updated_at generik
create or replace function set_updated_at() returns trigger as $$
begin
  new.updated_at = now();
  return new;
end;
$$ language plpgsql;

-- ============ 1. users (profil aplikasi; identitas auth di auth.users) ============
create table users (
  id uuid primary key references auth.users(id) on delete cascade,
  role user_role not null default 'customer',
  full_name text not null,
  phone text, -- E.164, contoh +62812xxxx; unik bila terisi
  avatar_url text, -- path Storage, bukan URL publik
  fcm_token text, -- token perangkat terakhir; diperbarui tiap login.
  -- CATATAN (Zero Budget): kolom ini DISIMPAN untuk kesiapan integrasi
  -- FCM, tetapi FCM berstatus BELUM AKTIF — tidak ada push jarak jauh
  -- sampai Riki menyetujuinya. Notifikasi tahap awal = lokal + in-app.
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint phone_format check (phone is null or phone ~ '^\+62[0-9]{8,13}$')
);
create unique index users_phone_unique on users(phone)
  where phone is not null and deleted_at is null;
create trigger users_updated_at before update on users
  for each row execute function set_updated_at();

-- ============ 2. customer_profiles ============
create table customer_profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references users(id) on delete cascade,
  default_address_id uuid, -- FK ditambah setelah tabel addresses dibuat
  total_bookings int not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger customer_profiles_updated_at before update on customer_profiles
  for each row execute function set_updated_at();

-- ============ 3. partner_profiles ============
create table partner_profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null unique references users(id) on delete cascade,
  display_name text not null, -- nama usaha / nama tampil
  bio text,
  verification_status partner_verification not null default 'pending',
  verification_note text, -- alasan penolakan / catatan admin
  verified_at timestamptz,
  verified_by uuid references users(id),
  is_online boolean not null default false,
  rating_avg numeric(3,2) not null default 0, -- dihitung ulang tiap review (0003)
  rating_count int not null default 0,
  total_jobs int not null default 0,
  base_lat numeric(10,7), base_lng numeric(10,7), -- titik layanan mitra
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create trigger partner_profiles_updated_at before update on partner_profiles
  for each row execute function set_updated_at();

-- ============ 4. partner_documents (bucket privat; hanya path yang disimpan) ============
create table partner_documents (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references partner_profiles(id) on delete cascade,
  doc_type doc_type not null,
  storage_path text not null, -- mis. partner_docs/<partner_id>/ktp.jpg
  status doc_status not null default 'pending',
  reviewed_by uuid references users(id),
  reviewed_at timestamptz,
  review_note text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index partner_documents_partner_idx on partner_documents(partner_id, status);
create trigger partner_documents_updated_at before update on partner_documents
  for each row execute function set_updated_at();

-- ============ 5. categories ============
create table categories (
  id uuid primary key default gen_random_uuid(),
  parent_id uuid references categories(id) on delete restrict,
  name text not null,
  slug text not null unique,
  description text,
  image_url text, -- path Storage
  icon text, -- nama ikon (material symbols)
  sort_order int not null default 0,
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint no_self_parent check (parent_id is null or parent_id <> id)
);
create index categories_parent_idx on categories(parent_id) where deleted_at is null;
create trigger categories_updated_at before update on categories
  for each row execute function set_updated_at();

-- ============ 6. services (layanan dalam kategori; harga acuan) ============
create table services (
  id uuid primary key default gen_random_uuid(),
  category_id uuid not null references categories(id) on delete restrict,
  name text not null,
  slug text not null,
  description text,
  base_price int, -- IDR, acuan; harga final di partner_services
  unit text not null default 'per pekerjaan', -- per jam / per m2 / per pekerjaan
  image_url text,
  is_active boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint services_slug_unique unique (category_id, slug)
);
create index services_category_idx on services(category_id) where deleted_at is null;
create trigger services_updated_at before update on services
  for each row execute function set_updated_at();

-- ============ 7. partner_services (harga & ketersediaan PER MITRA) ============
create table partner_services (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references partner_profiles(id) on delete cascade,
  service_id uuid not null references services(id) on delete restrict,
  price int not null check (price >= 0), -- IDR, harga final yang dilihat pelanggan
  description text, -- catatan mitra (termasuk yang dikerjakan)
  is_available boolean not null default true,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint partner_service_unique unique (partner_id, service_id)
);
create index partner_services_lookup_idx on partner_services(service_id, is_available)
  where deleted_at is null;
create trigger partner_services_updated_at before update on partner_services
  for each row execute function set_updated_at();

-- ============ 8. addresses ============
create table addresses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references users(id) on delete cascade,
  label text not null, -- Rumah / Kantor / Lainnya
  address_text text not null,
  kelurahan text, kecamatan text, kota text, provinsi text,
  postal_code text,
  lat numeric(10,7), lng numeric(10,7),
  is_default boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index addresses_user_idx on addresses(user_id);
create trigger addresses_updated_at before update on addresses
  for each row execute function set_updated_at();

-- FK tunda dari customer_profiles:
alter table customer_profiles
  add constraint customer_profiles_address_fk
  foreign key (default_address_id) references addresses(id) on delete set null;

-- ============ 9. service_areas (kelurahan/kecamatan + radius) ============
create table service_areas (
  id uuid primary key default gen_random_uuid(),
  partner_id uuid not null references partner_profiles(id) on delete cascade,
  kecamatan text,
  kelurahan text,
  kota text not null,
  radius_km int check (radius_km is null or (radius_km >= 1 and radius_km <= 100)),
  created_at timestamptz not null default now(),
  constraint area_scope check (kecamatan is not null or kelurahan is not null or radius_km is not null)
);
create index service_areas_partner_idx on service_areas(partner_id);

-- ============ 10. bookings (inti sistem) ============
create table bookings (
  id uuid primary key default gen_random_uuid(),
  booking_code text not null unique, -- SWN-YYYYMMDD-XXXX, dibuat trigger (0003)
  customer_id uuid not null references users(id) on delete restrict,
  partner_id uuid not null references partner_profiles(id) on delete restrict,
  partner_service_id uuid not null references partner_services(id) on delete restrict,
  address_id uuid references addresses(id) on delete set null,
  address_snapshot text not null, -- alamat saat order (anti berubah)
  scheduled_at timestamptz not null, -- jadwal yang dipilih pelanggan
  status booking_status not null default 'pending',
  service_price int not null check (service_price >= 0), -- harga saat order (snapshot)
  service_fee int not null default 0 check (service_fee >= 0),
  total_price int not null check (total_price >= 0), -- service_price + service_fee
  commission_amount int not null default 0 check (commission_amount >= 0),
  partner_amount int not null check (partner_amount >= 0), -- total - komisi (hak mitra)
  payment_method payment_method,
  notes text,
  cancel_reason text,
  cancelled_by uuid references users(id),
  completed_at timestamptz,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint amounts_consistent check (total_price = service_price + service_fee),
  constraint partner_share_consistent check (partner_amount = total_price - commission_amount)
);
create index bookings_customer_idx on bookings(customer_id, status, created_at desc);
create index bookings_partner_idx on bookings(partner_id, status, created_at desc);
create index bookings_scheduled_idx on bookings(scheduled_at)
  where status in ('pending', 'accepted');
create trigger bookings_updated_at before update on bookings
  for each row execute function set_updated_at();

-- ============ 11. booking_status_history (append-only) ============
create table booking_status_history (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references bookings(id) on delete cascade,
  from_status booking_status,
  to_status booking_status not null,
  changed_by uuid references users(id),
  note text,
  created_at timestamptz not null default now()
);
create index booking_history_idx on booking_status_history(booking_id, created_at);
-- Setiap UPDATE status di bookings WAJIB disertai baris history.
-- Ditegakkan oleh function transition_booking() di 0003 + RLS di 0002
-- (tidak ada peran yang boleh UPDATE/DELETE tabel ini).

-- ============ 12. payments ============
create table payments (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references bookings(id) on delete restrict,
  method payment_method not null,
  status payment_status not null default 'unpaid',
  amount int not null check (amount > 0), -- IDR
  currency text not null default 'IDR',
  gateway text, -- 'xendit' | 'midtrans' | null (tunai)
  gateway_ref text, -- invoice/payment id gateway
  idempotency_key text not null unique, -- kunci anti transaksi ganda
  paid_at timestamptz,
  expires_at timestamptz, -- batas bayar (VA/QRIS)
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index payments_booking_idx on payments(booking_id);
create index payments_gateway_ref_idx on payments(gateway, gateway_ref);
create trigger payments_updated_at before update on payments
  for each row execute function set_updated_at();

-- ============ 13. payment_events (append-only, jejak audit uang) ============
create table payment_events (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references payments(id) on delete cascade,
  event_type text not null, -- created | webhook_received | paid | failed |
  -- refund_requested | refunded | expired
  gateway_status text,
  raw_payload jsonb, -- payload webhook (untuk rekonsiliasi)
  created_at timestamptz not null default now()
);
create index payment_events_payment_idx on payment_events(payment_id, created_at);
-- RLS: tidak ada peran yang boleh UPDATE/DELETE payment_events (0002).

-- ============ 14. reviews (satu per booking) ============
create table reviews (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null unique references bookings(id) on delete cascade,
  customer_id uuid not null references users(id) on delete restrict,
  partner_id uuid not null references partner_profiles(id) on delete restrict,
  rating int not null check (rating between 1 and 5),
  comment text,
  deleted_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index reviews_partner_idx on reviews(partner_id, created_at desc)
  where deleted_at is null;
create trigger reviews_updated_at before update on reviews
  for each row execute function set_updated_at();

-- ============ 15. notifications (in-app + jejak push) ============
create table notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references users(id) on delete cascade,
  booking_id uuid references bookings(id) on delete set null,
  title text not null,
  body text not null,
  type text not null, -- booking_update | payment | verification | complaint | system
  is_read boolean not null default false,
  push_sent boolean not null default false,
  push_error text,
  created_at timestamptz not null default now()
);
create index notifications_user_idx on notifications(user_id, is_read, created_at desc);

-- ============ 16. complaints ============
create table complaints (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null references bookings(id) on delete restrict,
  filed_by uuid not null references users(id) on delete restrict,
  against_user_id uuid references users(id),
  category text not null, -- tidak_datang | hasil_buruk | pembayaran | perilaku | lainnya
  description text not null,
  status complaint_status not null default 'open',
  resolution text,
  resolved_by uuid references users(id),
  resolved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index complaints_booking_idx on complaints(booking_id, status);
create trigger complaints_updated_at before update on complaints
  for each row execute function set_updated_at();

-- ============ 17. commissions (jejak komisi per booking selesai) ============
create table commissions (
  id uuid primary key default gen_random_uuid(),
  booking_id uuid not null unique references bookings(id) on delete restrict,
  partner_id uuid not null references partner_profiles(id) on delete restrict,
  rate_percent numeric(5,2) not null check (rate_percent >= 0 and rate_percent <= 100),
  commission_amount int not null check (commission_amount >= 0),
  partner_amount int not null check (partner_amount >= 0),
  payout_status text not null default 'pending', -- pending | requested | paid | rejected
  payout_ref text, -- referensi disbursement Xendit
  paid_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index commissions_payout_idx on commissions(payout_status, created_at);
create trigger commissions_updated_at before update on commissions
  for each row execute function set_updated_at();

-- ============ 18. admin_activity_logs (append-only) ============
create table admin_activity_logs (
  id uuid primary key default gen_random_uuid(),
  admin_id uuid not null references users(id) on delete restrict,
  action text not null, -- verify_partner | set_commission | change_role |
  -- cancel_booking | resolve_complaint | ...
  target_type text, -- partner | booking | user | category | ...
  target_id uuid,
  detail jsonb,
  created_at timestamptz not null default now()
);
create index admin_logs_admin_idx on admin_activity_logs(admin_id, created_at desc);
-- RLS: hanya admin yang boleh SELECT; tidak ada yang boleh UPDATE/DELETE (0002).
