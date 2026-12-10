# PHASE 09 — Partner "Jadwal Hari Ini" (Today's Schedule) — Report

Date: 10 Dec 2026 (WIB). Branch: `main`. Base commit: `bdafaf9`.

## Outcome

SEWAAN MITRA now has a "Jadwal Hari Ini" screen: every order for the
logged-in partner, for today (WIB), sorted by time (nearest first).
Each row shows the time, customer name, service, and status. Orders
that are finished or cancelled stay visible for the day but are
struck through. Tapping an order opens the existing order detail
(`/pesanan/:id`). The screen is reachable from Partner Home via a
clear "Jadwal Hari Ini" menu entry (first menu item).

## Schema decision

- **No new table or column is needed for the schedule itself.**
  `bookings` already has `partner_id` and `scheduled_at`, so filtering
  and sorting are done in code.
- **Migration 0018 IS needed, but only for the customer name.**
  The old RLS policy (`customer_profiles_select`, migration 0002)
  lets only the profile owner and admins read `customer_profiles`,
  so a partner could not read the name of their own customer.
  Migration `0018_partner_booked_customer_names.sql` adds one narrow
  policy: a partner may SELECT a `customer_profiles` row only when
  that customer has at least one booking with that partner (matched
  through `partner_profiles.user_id = auth.uid()`). Customers who
  never booked with that partner stay invisible to them. No billing
  or limit changes.
- **Do NOT run any push script in this Codespace.** For Riki, one step
  after this commit (only the migration needs pushing):

```bash
./supabase/run-push-0018-partner-booked-customer-names.sh
```

  Until 0018 is pushed, the screen still works: a customer whose name
  cannot be read yet is shown as "Pelanggan" instead of an id.

## Files changed / created

- Created `lib/features/partner/partner_today_schedule.dart` — pure
  filtering/sorting logic in WIB (UTC+7): only this partner, only
  today, ascending time, yesterday/tomorrow excluded, finished
  statuses (`completed`, `cancelled`) flagged.
- Created `lib/features/partner/partner_today_schedule_page.dart` —
  the "Jadwal Hari Ini" screen (loading / error / empty states,
  pull-to-refresh, tap opens the existing detail page).
- Created `test/partner_today_schedule_test.dart` — 11 tests.
- Modified `lib/data/repositories/partner_repository.dart` —
  `myBookings` now also selects `partner_id` and
  `partner_service_id`; added `bookedCustomerNames()` (reads
  `customer_profiles` for the booked customers only).
- Modified `lib/app/router.dart` — route `jadwal-hari-ini` under
  `/partner`.
- Modified `lib/features/partner/partner_home_page.dart` —
  "Jadwal Hari Ini" menu entry, first in the menu.
- Created `supabase/migrations/0018_partner_booked_customer_names.sql`.
- Created `supabase/run-push-0018-partner-booked-customer-names.sh`
  (copied from the 0017 script pattern; **not run**).

## Verification

- `flutter test` (all tests): **51 passed, 0 failed**
  ("All tests passed!"), including the 11 new schedule tests.
- `flutter analyze --no-fatal-infos`: **exit 0, 0 errors, 0 warnings**
  (120 infos, all pre-existing in the repo, e.g. deprecated
  `package:flutter/material.dart` usage in older files).
- `dart format` applied to the changed Dart files.
- Secret scan on all changed/added files (patterns: `eyJ`, `ghp_`,
  `github_pat_`, `BEGIN PRIVATE KEY`, `.pem`, `.jks`, `.env`,
  `password`): **no matches, nothing removed**. The 0018 push
  script is a copy of the already-committed 0017 script; it contains
  no token or password value (only the environment-variable
  references already present in 0017).
- Contrast: the screen uses only theme colors (`onSurface`,
  `onSurfaceVariant`) and the default `Chip` (same as Partner
  Orders). Finished orders are struck through, not dimmed with
  opacity, so their text keeps full contrast in light and dark mode.

## Known issues / notes

- The Codespace stopped by itself while the first full `flutter test`
  run was in progress (it had already reported "Remote Extension host
  terminated" three times) and was restarted from the "Codespace is
  stopped" screen. No work was lost: all files and the git state
  survived the restart, and the full test suite was re-run afterwards
  (51 passed).
- The status chip uses the default `Chip` (like Partner Orders)
  instead of `SewanColors.forBookingStatus`: the analyzer in this
  Codespace reports `SewanColors` as undefined from new files under
  `lib/features/partner/` (verified with a minimal probe file),
  while the identical usage in `lib/features/booking/` resolves
  fine. The plain chip keeps the same contrast guarantees.
- The package name is `sewaan` (pubspec), not `sewaan_app` — new
  files must import `package:sewaan/...`; lib files use relative
  imports for internal files.
- No APK was built in this Codespace. Billing/limits were not touched.
