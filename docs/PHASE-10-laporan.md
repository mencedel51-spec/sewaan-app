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
- **Nothing new for Riki to push in this round** — this round adds no migration.
  Two migrations from earlier rounds are still pending, though — see §9.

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
- While reviewing the `git diff`, terminal text went into the `less` pager and
  created a stray empty `is_options.yaml` file; it was deleted before the
  commit and is not in the commit (exactly 6 files).
- Flutter and Dart in this Codespace are at `~/flutter/bin`, not on `PATH`.

## Build + APK verification

- GitHub Actions run #48500428276 SUCCEEDED in full in 8m26s: Analyze passed, Tests passed, and both APKs were built and uploaded as artifacts.
- Verification was done independently from the Actions artifacts, before replacing the Release.

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 61,953,854 | 19e7022ea38c71d2dfc6a217c26ef94d017330cb39647a5a2b82af5c95376ca2 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 61,929,366 | 675e121f20f837206cc7b92cd98332e6686ad1b396b0bdabbe28886f15db187a | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` differs from Phase 09 in both APKs, and differs between the two flavors — the new code is proven to be included, and the entry points are not swapped.
- Both APKs have the INTERNET permission.
- The consumer icon is the new gradient S; the partner icon remains blue (5 different mipmap densities).

## Release

- The assets of Release `v0.1-sewaan` were replaced with these two verified APKs (file names unchanged: `sewaan-konsumen.apk` and `sewaan-mitra.apk`).
- The stable links were verified WITHOUT login: both return HTTP 200, and their size and SHA-256 are exactly the same as the verified APKs.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## ATTENTION — TWO migrations from earlier rounds have STILL NOT entered the cloud

- Migrations 0017 (landmark column on saved addresses) and 0018 (customer names for partners) have not yet been pushed to the cloud. This round itself adds no migration.
- Until 0018 is run, the Jadwal Hari Ini screen still works, but customer names show as "Pelanggan".
- One push applies all pending migrations at once, so Riki runs a single command with the DB password:

```sh
./supabase/run-push-0017-saved-address-landmark.sh
```

## Not yet tested on a device

- Laporan Mingguan (Weekly Report) on a phone — per Riki's rule, testing on a phone is held until the whole queue is finished; Riki, do NOT download/test it yet.

## Next

- Tombol Butuh Bantuan (Help Button).
