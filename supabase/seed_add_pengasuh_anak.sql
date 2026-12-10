-- SEWAAN - Add one service to the catalog: Pengasuh Anak, 9 Dec 2026.
-- NEW file. Do NOT edit migrations 0001-0012, supabase/seed.sql or supabase/seed_services.sql. Do NOT re-run the full seed.
-- Owner runs only (it writes to Supabase Cloud): ./supabase/run-seed-add-pengasuh-anak.sh
-- Idempotent / safe to re-run: the subcategory uses ON CONFLICT (slug) DO NOTHING and the service uses ON CONFLICT (category_id, slug) DO NOTHING (see 0001_init.sql: services has UNIQUE (category_id, slug); categories has UNIQUE (slug)).
-- PRICE: Rp100.000 per hari is a PROPOSED base price (services.base_price). The admin can change it later through Patokan Harga in the Admin Dashboard.
-- PLACEMENT: parent category 'kebutuhan-harian' (Kebutuhan Harian, verified in supabase/seed.sql) - no new top-level category. No existing subcategory fits Pengasuh Anak, so one new subcategory is added below, with the same name/slug as the service, following supabase/seed_services.sql.
-- NOT included: Guru Silat - NOT approved, the owner is still considering it. Do NOT add it.

-- 1. New subcategory (1). Parent slug verified against supabase/seed.sql: kebutuhan-harian.
insert into categories (parent_id, name, slug, description, icon, sort_order, is_active)
select c.id, v.name, v.slug, v.description, v.icon, v.sort_order, true
from categories c
join (values
  ('kebutuhan-harian', 'Pengasuh Anak', 'pengasuh-anak', 'Childcare / babysitting for children at home.', 'child_care', 1)
) as v(parent_slug, name, slug, description, icon, sort_order)
  on c.slug = v.parent_slug
on conflict (slug) do nothing;

-- 2. Service (1). Service slug = subcategory slug; service name = subcategory name. category_id is resolved from the subcategory slug, so the subcategory above must come first. Columns verified against 0001_init.sql: category_id, name, slug, unit, base_price, is_active.
insert into services (category_id, name, slug, unit, base_price, is_active)
values
  ((select id from categories where slug = 'pengasuh-anak'), 'Pengasuh Anak', 'pengasuh-anak', 'per hari', 100000, true)
on conflict (category_id, slug) do nothing;

-- 3. Verification (read-only; run after the inserts above).
-- Expected: 18 active services (17 from seed_services.sql + 1 here).
select count(*) as active_services from services where is_active = true; -- expected 18
select s.name, s.slug, s.unit, s.base_price, s.is_active, c.slug as category_slug
from services s
join categories c on c.id = s.category_id
where s.slug = 'pengasuh-anak'; -- expected 1 row: Pengasuh Anak, pengasuh-anak, per hari, 100000, true, pengasuh-anak
select count(*) as new_subcategory from categories where slug = 'pengasuh-anak'; -- expected 1
