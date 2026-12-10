# SEWAAN split into two apps (consumer + partner)

Date: 2026-12-07. Branch: main. All changes uncommitted (no commit/push).

## Approach chosen: flavors (option b)

One Flutter codebase, two flavors:

- `consumer` — the existing SEWAAN app, unchanged as the default flavor.
  Application ID `com.example.sewaan`, entry `lib/main.dart`.
- `partner` — the new SEWAAN MITRA app. Application ID
  `com.example.sewaan.mitra`, label `SEWAAN MITRA` (all capitals),
  entry `lib/main_partner.dart`.

Why flavors instead of two projects sharing code: one shared `lib`, no code
duplication, no package extraction, one Supabase backend config, one
`flutter analyze` / build pipeline, and the consumer app keeps building
exactly as before. The flavor is chosen at build time
(`--flavor consumer` / `--flavor partner`); the router redirects each
flavor to its own home (`/customer` or `/partner`).

Defined in `android/app/build.gradle.kts` (`flavorDimensions "app"`,
`productFlavors`) and `android/app/src/main/AndroidManifest.xml`
(`android:label="${appName}"`). Flavor config lives in
`lib/app/app_flavor.dart` (`AppFlavor`, `AppFlavorConfig`).

## Shared backend (unchanged)

Both apps use the same Supabase project (database, auth, tables). No
migration 0001-0008 was changed, no Edge Function was deployed, no cloud
data was changed. Consumer orders flow into the partner app through the
same `bookings`, `partner_services`, `payments`, `partner_profiles` tables.

## SEWAAN MITRA (partner app) — what was built

- Partner auth / registration: `lib/features/partner/partner_register_page.dart`
  (creates a `partner_profiles` row, verification status `pending`),
  then document verification.
- Partner dashboard: `lib/features/partner/partner_home_page.dart`
  (verification banner, online switch, today's orders, completed
  earnings, menu to orders/services/wallet/verification/profile).
- Manage services and prices: `lib/features/partner/partner_services_page.dart`
  (list own services, edit price, availability switch, delete, add from
  the service catalogue).
- Accept and manage orders: `lib/features/partner/partner_orders_page.dart`
  (filter chips, accept / reject / on the way / in progress / completed
  through the `transition_booking()` RPC). Cash is NOT marked PAID — that
  step is intentionally not implemented, waiting for the owner's Q-a-Q-d
  answers.
- Earnings / wallet: `lib/features/partner/partner_wallet_page.dart`
  (completed earnings from `partner_amount`, cash, commission, order /
  payment / commission history, honest empty states).
- Partner verification: `lib/features/partner/partner_verification_page.dart`
  (KTP + selfie-with-KTP upload with `image_picker` to the private
  `partner_docs` storage bucket, `partner_documents` rows with status
  `pending`). The admin approval screen is still missing (admin is out of
  scope for this round); partners stay "waiting verification" until an
  admin approves them.
- Data access: `lib/data/repositories/partner_repository.dart`
  (profile, services, bookings, transitions, payments, commissions,
  documents).

## SEWAAN (consumer app) — what changed in this round

- Home already sorted categories by `sort_order`
  (`CategoryRepository.mainCategories()` orders by `sort_order`). Verified:
  the column already exists and is filled by the seed (1-11), and the RLS
  policy `categories_admin_all` (FOR ALL, `USING (is_admin())`) already
  lets an admin UPDATE `sort_order`. No new migration was created and none
  was pushed.
- Owner reorder control: Admin Dashboard -> "Atur Urutan Kategori"
  (`/admin/kategori-urutan`, `lib/features/admin/category_order_page.dart`)
  — up/down buttons swap `sort_order` of adjacent categories in an admin
  session. Not in the consumer flow.
- Initial `sort_order` (owner's order): 1 Sewa Kebutuhan Harian,
  2 Sewa Rumah Tangga, 3 Cleaning Service, 4 Teknisi & Perbaikan,
  5 Otomotif, 6 Kecantikan, 7 Pendidikan, 8 Pengiriman, 9 Jasa Angkut,
  10 Jasa Profesional, 11 Sewa Lainnya. Applied to `supabase/seed.sql`
  (only the 9 category `sort_order` numbers changed; verified with
  `git diff --numstat`: 9 insertions, 9 deletions, no service rows
  touched) so fresh installs get the same order. The matching script
  `supabase/run-set-order.sh` is prepared for the owner to run against
  cloud (asks for the DB password with `read -s`, uses the transaction
  pooler, then unsets the password). It has NOT been run to cloud.
- Complaint button: Home ("Pengaduan" button) and order detail
  ("Laporkan mitra"), opening `/customer/pengaduan`
  (`lib/features/complaints/complaint_page.dart`). The customer picks one
  of their own bookings, chooses a category, writes the problem, and
  submits; the app checks booking ownership (Q1) and inserts a row into
  `complaints` (status `open`). The table holds the written decision,
  resolution, resolver and timestamps for the admin side (Q2-Q6); the
  admin decision / appeal flow itself is out of scope for this round.
- Emergency button (SIMULATION only): Home (red "DARURAT (SIMULASI)"
  button) and order detail, opening `/customer/darurat`
  (`lib/features/complaints/emergency_page.dart`). The button files an
  emergency report as a DARURAT-priority complaint (top of the admin
  queue). There is NO call centre yet, NO phone/WhatsApp number, and NO
  real call is connected. The screen is clearly marked SIMULASI DARURAT
  and states that no call centre exists. Do not treat it as a real
  emergency call.
- Rating & reviews: after a completed order, the consumer can rate the
  partner (stars + short review) at `/customer/ulasan/:bookingId`
  (`lib/features/review/review_page.dart`, `reviews` table, one review
  per booking). Partner ratings are shown in partner/service detail
  (`lib/features/customer/partner_rating_card.dart`). Needs a completed
  order, so it cannot be tried end-to-end while cloud has 0 bookings.
- Chat to partner: a WhatsApp button in partner/service detail and order
  detail opens WhatsApp to the partner's number from the partner profile
  (`lib/core/whatsapp.dart`, `wa.me` link). No own chat was built (Rp0).
  Needs a partner with a phone number; the button honestly says so when
  there is none. No number was invented.
- Clear order status: order detail shows a timeline — accepted,
  departed, completed — from `booking_status_history`
  (`lib/features/booking/booking_timeline.dart`). Needs a booking with
  history; empty state is shown otherwise.
- Search: a search field on Home (`/customer/cari`,
  `lib/features/customer/search_page.dart`) searches categories,
  services and partners (for example "kuli" or "pijit"). Cloud currently
  has 0 services/partners, so results are honestly empty until data
  exists.

## Admin

Not built (out of scope, decided later), except the category-order screen
above, which is the only admin surface added.

## Quality check

`flutter analyze` (Flutter 3.50.2): **0 errors, 0 warnings, 55 info**.
The info items are pre-existing deprecation notices (for example
`package:flutter/material.dart` and `DropdownButtonFormField.value`
deprecations) and do not block the build.

## APK build status — PENDING (key not available)

The debug APKs could not be built in this session because the Supabase
anon key was not available: the Supabase CLI is not logged in (no access
token; `supabase projects list` reports "Access token not provided"),
and there is no `.env` file with the keys. No key value was extracted,
displayed, or written anywhere. Once the owner supplies the key through
the secure channel, build with:

```sh
flutter build apk --debug --flavor consumer -t lib/main.dart \
  --dart-define SUPABASE_URL=https://<project-ref>.supabase.co \
  --dart-define SUPABASE_ANON_KEY=<anon-key>

flutter build apk --debug --flavor partner -t lib/main_partner.dart \
  --dart-define SUPABASE_URL=https://<project-ref>.supabase.co \
  --dart-define SUPABASE_ANON_KEY=<anon-key>
```

Expected outputs: `build/app/outputs/flutter-apk/consumer/debug/`
(`app-consumer-debug.apk`) and `.../partner/debug/`
(`app-partner-debug.apk`). Serve each output folder on its own public
port (for example partner on 8000, consumer on 8001) and verify each
link with curl (HTTP 200, Content-Length matches, SHA256 matches,
APK magic bytes `50 4B 03 04`). Do not swap the two links.

## Honest limits of what the owner can try now

- Cloud still has 0 services / partners / bookings, so most flows show
  honest empty states until real data exists. No partner, order or service
  data was invented for simulation.
- Rating needs a completed order; WhatsApp chat needs a partner phone
  number; the wallet needs orders; the timeline needs booking history.
- The emergency button is a simulation only (see above).
- The admin approval screen for partner verification is still needed.
- Cash becoming PAID is not implemented (waiting for Q-a-Q-d).
