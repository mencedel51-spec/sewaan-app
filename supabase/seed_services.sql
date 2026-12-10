-- SEWAAN - Service catalog seed (services only), 8 Dec 2026.
-- NEW file. Do NOT edit migrations 0001-0011 or supabase/seed.sql.
-- Owner runs it only (it writes to Supabase Cloud): ./supabase/run-seed-services.sh
-- Idempotent / safe to re-run: subcategories use ON CONFLICT (slug) DO NOTHING
-- and services use ON CONFLICT (category_id, slug) DO NOTHING (see 0001_init.sql:
-- services has UNIQUE (category_id, slug); categories has UNIQUE (slug)).
--
-- PRICES: base_price values are Putri's PROPOSED prices, except one:
--   * Cuci Sofa & Karpet Rp120.000 is Riki's FIXED price (from his promo), NOT a proposal.
--   * All other prices are proposals only. Riki, as admin, can change any of them
--     later through the price guide (patokan harga).
--
-- ANTAR JEMPUT: "Antar Jemput Anak/Kerja" is included at Riki's request
-- (8 Dec 2026, 21:45 WIB: "Antar jemput sekalian aja.. sambil kita evaluasi").
-- It is UNDER EVALUATION while it runs. General on-demand ojek is still NOT
-- included - only this scheduled school/work pickup and drop-off is.
--
-- NOT included (not approved): nothing else. Laundry, Cuci Sofa & Karpet,
-- Pangkas Rambut and Jahit/Permak were all approved by Riki on 8 Dec 2026
-- (21:46 WIB: "Masukan") and are included below.

-- ---------------------------------------------------------------------------
-- 1. New subcategories (7). Parent slugs verified against supabase/seed.sql:
--    kecantikan, cleaning-service, rumah-tangga, lainnya.
--    Placement:
--    * Urut/Pijit + Pangkas Rambut -> kecantikan (its description in seed.sql
--      already covers pijat and potong rambut).
--    * Beres Halaman + Cuci Sofa & Karpet -> cleaning-service (cleaning work).
--    * Laundry + Jahit/Permak -> rumah-tangga (household / clothing care,
--      alongside Setrika).
--    * Antar Jemput Anak/Kerja -> lainnya. It carries passengers on a schedule,
--      so it does NOT belong under 'jasa-angkut' (goods / moving) or
--      'kebutuhan-harian' (daily shopping / errands); 'lainnya' is the parent
--      seed.sql provides for services that fit no other category.
-- ---------------------------------------------------------------------------
insert into categories (parent_id, name, slug, description, icon, sort_order, is_active)
select c.id, v.name, v.slug, v.description, v.icon, v.sort_order, true
from categories c
join (values
  ('kecantikan',      'Urut/Pijit',              'urut-pijit',               'Traditional massage / pijit.', 'spa', 1),
  ('kecantikan',      'Pangkas Rambut',          'pangkas-rambut',           'Haircut.', 'content_cut', 2),
  ('cleaning-service','Beres Halaman',           'beres-halaman',            'Yard clearing and tidying.', 'yard', 3),
  ('cleaning-service','Cuci Sofa & Karpet',      'cuci-sofa-karpet',         'Sofa and carpet cleaning.', 'cleaning_services', 4),
  ('rumah-tangga',    'Laundry',                 'laundry',                  'Laundry / clothes washing.', 'local_laundry_service', 3),
  ('rumah-tangga',    'Jahit/Permak',            'jahit-permak',             'Sewing, tailoring and clothing alterations.', 'straighten', 4),
  ('lainnya',         'Antar Jemput Anak/Kerja', 'antar-jemput-anak-kerja',  'Scheduled school / work pickup and drop-off for passengers.', 'directions_car', 1)
) as v(parent_slug, name, slug, description, icon, sort_order)
  on c.slug = v.parent_slug
on conflict (slug) do nothing;

-- ---------------------------------------------------------------------------
-- 2. Services (17). Service slug = subcategory slug; service name = subcategory
--    name. category_id is resolved from the subcategory slug, so the order
--    above (subcategories first) matters. Columns verified against
--    0001_init.sql: category_id, name, slug, unit, base_price, is_active.
-- ---------------------------------------------------------------------------
insert into services (category_id, name, slug, unit, base_price, is_active) values
  ((select id from categories where slug = 'art-harian'),               'ART Harian',               'art-harian',               'per hari',      150000, true), -- proposed
  ((select id from categories where slug = 'setrika'),                  'Setrika',                  'setrika',                  'per kg',        10000,  true), -- proposed
  ((select id from categories where slug = 'laundry'),                  'Laundry',                  'laundry',                  'per kg',        10000,  true), -- proposed
  ((select id from categories where slug = 'jahit-permak'),             'Jahit/Permak',             'jahit-permak',             'per pekerjaan', 50000,  true), -- proposed
  ((select id from categories where slug = 'bersih-rumah'),             'Bersih Rumah',             'bersih-rumah',             'per pekerjaan', 150000, true), -- proposed
  ((select id from categories where slug = 'cuci-ac'),                  'Cuci AC',                  'cuci-ac',                  'per unit',      75000,  true), -- proposed
  ((select id from categories where slug = 'beres-halaman'),            'Beres Halaman',            'beres-halaman',            'per pekerjaan', 100000, true), -- proposed
  ((select id from categories where slug = 'cuci-sofa-karpet'),         'Cuci Sofa & Karpet',       'cuci-sofa-karpet',         'per pekerjaan', 120000, true), -- RIKI FIXED price (promo), not a proposal
  ((select id from categories where slug = 'listrik'),                  'Listrik',                  'listrik',                  'per pekerjaan', 100000, true), -- proposed
  ((select id from categories where slug = 'servis-elektronik'),        'Servis Elektronik',        'servis-elektronik',        'per pekerjaan', 100000, true), -- proposed
  ((select id from categories where slug = 'cuci-motor'),               'Cuci Motor',               'cuci-motor',               'per unit',      25000,  true), -- proposed
  ((select id from categories where slug = 'cuci-mobil'),               'Cuci Mobil',               'cuci-mobil',               'per unit',      50000,  true), -- proposed
  ((select id from categories where slug = 'les-privat'),               'Les Privat',               'les-privat',               'per jam',       50000,  true), -- proposed
  ((select id from categories where slug = 'les-mengaji'),              'Les Mengaji',              'les-mengaji',              'per jam',       40000,  true), -- proposed
  ((select id from categories where slug = 'urut-pijit'),               'Urut/Pijit',               'urut-pijit',               'per jam',       100000, true), -- proposed
  ((select id from categories where slug = 'pangkas-rambut'),            'Pangkas Rambut',           'pangkas-rambut',           'per orang',     30000,  true), -- proposed
  ((select id from categories where slug = 'antar-jemput-anak-kerja'),  'Antar Jemput Anak/Kerja',  'antar-jemput-anak-kerja',  'per perjalanan', 25000, true)  -- proposed, UNDER EVALUATION (Riki, 8 Dec 2026)
on conflict (category_id, slug) do nothing;

-- ---------------------------------------------------------------------------
-- 3. Expected verification (run these by hand after the script; do not
--    uncomment them into the seed run itself):
--    select count(*) from services where is_active = true;  -- expected: 17
--    select s.name, c.slug as subcategory, s.unit, s.base_price
--      from services s join categories c on c.id = s.category_id
--      where s.is_active = true order by s.name;             -- expected: 17 rows
--    select count(*) from categories where slug in
--      ('urut-pijit','pangkas-rambut','beres-halaman','cuci-sofa-karpet',
--       'laundry','jahit-permak','antar-jemput-anak-kerja'); -- expected: 7
-- ---------------------------------------------------------------------------
