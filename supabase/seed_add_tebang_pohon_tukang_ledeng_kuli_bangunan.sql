-- SEWAAN - Add three services to the catalog: Tebang Pohon, Tukang Ledeng, Kuli Bangunan, 9 Dec 2026.
-- NEW file. Do NOT edit migrations 0001-0012, supabase/seed.sql or supabase/seed_services.sql. Do NOT re-run the full seed.
-- Owner runs only (it writes to Supabase Cloud): ./supabase/run-seed-add-tebang-pohon-tukang-ledeng-kuli-bangunan.sh
-- Idempotent / safe to re-run: the subcategories use ON CONFLICT (slug) DO NOTHING and the services use ON CONFLICT (category_id, slug) DO NOTHING (see 0001_init.sql: services has UNIQUE (category_id, slug); categories has UNIQUE (slug)).
-- PRICE: the base prices below are PROPOSED base prices (services.base_price). The admin can change them later through Patokan Harga in the Admin Dashboard. Riki can correct them.
-- PLACEMENT: existing top-level categories only - no new top-level category. Tebang Pohon under 'cleaning-service' (Cleaning Service), Tukang Ledeng under 'rumah-tangga' (Rumah Tangga), Kuli Bangunan under 'lainnya' (Lainnya). No existing subcategory fits any of the three, so one new subcategory is added per service below, with the same name/slug as the service, following supabase/seed_services.sql.

-- 1. New subcategories (3). Parent slugs verified against supabase/seed.sql and supabase/seed_services.sql: cleaning-service, rumah-tangga, lainnya. sort_order is the next free value per parent (cleaning-service max 4 -> 5, rumah-tangga max 4 -> 5, lainnya max 1 -> 2).
insert into categories (parent_id, name, slug, description, icon, sort_order, is_active)
select c.id, v.name, v.slug, v.description, v.icon, v.sort_order, true
from categories c
join (values
  ('cleaning-service', 'Tebang Pohon', 'tebang-pohon', 'Tree cutting / felling service.', 'park', 5),
  ('rumah-tangga', 'Tukang Ledeng', 'tukang-ledeng', 'Plumbing repair and installation.', 'plumbing', 5),
  ('lainnya', 'Kuli Bangunan', 'kuli-bangunan', 'Construction labourer by the day.', 'construction', 2)
) as v(parent_slug, name, slug, description, icon, sort_order)
on c.slug = v.parent_slug
on conflict (slug) do nothing;

-- 2. Services (3). Service slug = subcategory slug; service name = subcategory name. category_id is resolved from the subcategory slug, so the subcategories above must come first. Columns verified against 0001_init.sql: category_id, name, slug, unit, base_price, is_active.
insert into services (category_id, name, slug, unit, base_price, is_active)
values
  ((select id from categories where slug = 'tebang-pohon'), 'Tebang Pohon', 'tebang-pohon', 'per pohon', 150000, true),
  ((select id from categories where slug = 'tukang-ledeng'), 'Tukang Ledeng', 'tukang-ledeng', 'per pekerjaan', 100000, true),
  ((select id from categories where slug = 'kuli-bangunan'), 'Kuli Bangunan', 'kuli-bangunan', 'per hari', 150000, true)
on conflict (category_id, slug) do nothing;

-- 3. Verification (read-only; run after the inserts above).
-- Expected: 21 active services (18 now + 3 here).
select count(*) as active_services from services where is_active = true; -- expected 21
select s.name, s.slug, s.unit, s.base_price, s.is_active, sub.slug as subcategory_slug, parent.slug as parent_category_slug
from services s
join categories sub on sub.id = s.category_id
join categories parent on parent.id = sub.parent_id
where s.slug in ('tebang-pohon', 'tukang-ledeng', 'kuli-bangunan'); -- expected 3 rows: Tebang Pohon, tebang-pohon, per pohon, 150000, true, tebang-pohon, cleaning-service; Tukang Ledeng, tukang-ledeng, per pekerjaan, 100000, true, tukang-ledeng, rumah-tangga; Kuli Bangunan, kuli-bangunan, per hari, 150000, true, kuli-bangunan, lainnya
select count(*) as new_subcategories from categories where slug in ('tebang-pohon', 'tukang-ledeng', 'kuli-bangunan'); -- expected 3
