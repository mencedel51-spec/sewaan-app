# PHASE-10 — Laporan Mingguan Admin (SEWAAN)

## Summary

- Admin Dashboard now has a "Laporan Mingguan" menu (admin only) that
  shows the weekly summary for the current week (Monday–Sunday, WIB):
  completed orders, new partners, and incoming complaints — each with
  its detail list.
- The page can show the previous week ("Minggu lalu" button) and return
  to the current week ("Minggu ini" button).
- When a week has no data, every count shows 0 with a clear explanation
  instead of a blank screen.
- The page is guarded with the existing admin guard (`isAdminRole` /
  `AdminDeniedPage`), and follows the Laporan module pattern from
  `admin_reports_page.dart`.

## Schema decision

- **No new migration.** No table or column is needed; everything is
  aggregated from tables that already exist:
  - completed orders: `bookings.status = 'completed'`, dated by
    `bookings.completed_at` (fallback: `updated_at` when `completed_at`
    is null);
  - new partners: `partner_profiles.created_at`;
  - incoming complaints: `complaints.created_at`.
  - a partner's category is derived via `partner_services ->
    services.category_id -> categories.name` (partner_profiles has no
    category column); a booking's service name via
    `partner_services -> services.name`.
- There is no migration 0019 and no `run-push-0019-*.sh` script.
- **Nothing for Riki to push.** There is no one-step migration command
  for this round.

## Files changed

- `lib/features/admin/weekly_report.dart` (new) — pure-Dart week logic
  (Monday–Sunday in WIB) and the three filters, plus `WeeklyReportData`.
- `lib/features/admin/admin_weekly_report_page.dart` (new) — the admin
  page: week navigation, three summary counts, detail lists, empty
  states, loading and error states.
- `test/weekly_admin_report_test.dart` (new) — 11 tests for the week
  logic.
- `lib/features/admin/admin_dashboard_page.dart` — "Laporan Mingguan"
  menu entry and navigation to `/admin/laporan-mingguan`.
- `lib/app/router.dart` — nested route `laporan-mingguan` under `/admin`.
- `docs/PHASE-10-laporan.md` (new) — this report.

## Privacy

- Only admin can open the page (`isAdminRole` guard, same as the
  other admin pages); the router already restricts `/admin`.
- The order list shows booking code, service, partner, and completion
  date — no customer data. The complaint list shows category, the
  customer who filed it, and status, following
  `admin_complaints_page.dart` — no phone numbers or addresses.

## Test + analyze

- `flutter test` (all tests): 62 passed, 0 failed (11 new in
  `test/weekly_admin_report_test.dart`: Monday–Sunday WIB boundaries,
  completed orders this week vs last week, new partners, complaints,
  empty input, and the summary counts).
- `flutter analyze --no-fatal-infos`: 0 errors, 0 warnings. 121 info
  issues remain repo-wide (pre-existing, e.g. the `material.dart`
  deprecation that affects every file); 3 of them are in touched files
  and are the same pre-existing import info, not new code.
- Secret-scan on the changed files (JWT `eyJ`, `ghp_` / `github_pat_`,
  `BEGIN PRIVATE KEY`, `.env`, `.pem`, `.jks`, password assignments):
  clean — no secret found and nothing removed. The only `\.key`
  matches were Flutter `super.key` widget parameters, not secrets.
- All new/changed text uses theme colors only (no hardcoded colors),
  so contrast holds in light and dark mode like the other admin pages.

## Notes on execution

- No APK was built in the Codespace; the APK build runs in GitHub
  Actions (`.github/workflows/build-apks.yml`).
- No migration push script was run (there is no new migration).
- Billing/limits were not touched. The Codespace was not stopped.
- `dart format` also expanded two pre-existing single-line dashboard
  menu tuples that exceeded 80 columns; no behavior changed there.

## Build + APK verification

- Not built in the Codespace (per the round instructions). The CI
  workflow runs `flutter pub get`, `flutter analyze --no-fatal-infos`,
  `flutter test`, then builds the consumer and partner APKs.

## Release

- Commit: "SEWAAN: Laporan Mingguan Admin" on branch main (hash: see the round report).
- Branch: `main`, pushed to `origin`.

## Not yet tested on a device

- The page was verified by unit tests and `flutter analyze` only;
  no on-device run was done in this round.

## Next

- Riki: no action needed — there is no migration to push for this
  round. Optional: verify the page on a device after the CI APK.
