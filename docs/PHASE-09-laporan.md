# PHASE 09 — Partner "Jadwal Hari Ini" (Today's Schedule) — Report

Date: 10 Dec 2026 (WIB). Branch: `main`. Commit: `bec2703`.

## 1. Summary

SEWAAN MITRA now has a "Jadwal Hari Ini" (Today's Schedule) screen — all of the logged-in partner's orders for today (WIB), ordered nearest time first. Each row shows the time (HH:mm WIB), the customer name, the service, and the status. Completed and cancelled orders remain visible for that day, but are struck through. Tapping an order opens the existing order detail screen. It is reached from Beranda Mitra (Partner Home), as the first menu entry. When there are no orders, the screen shows "Belum ada pesanan hari ini" with a clear explanation in Bahasa Indonesia.

## 2. Schema decision

No new table or column is needed for the schedule — bookings already have `partner_id` and `scheduled_at`, so filtering and ordering are done in code.

The NEW migration 0018 (`supabase/migrations/0018_partner_booked_customer_names.sql`) is only for customer names: the old RLS policy (migration 0002) only allows the owner and admins to read `customer_profiles`, so a partner could not read the names of their own customers. 0018 adds one narrow policy: a partner may SELECT a `customer_profiles` row only when that customer has at least one booking with that partner (matched via `partner_profiles.user_id = auth.uid()`). A customer who has never booked with that partner remains invisible to them.

The push script `supabase/run-push-0018-partner-booked-customer-names.sh` was created following the pattern of the older scripts and has NOT been run yet.

## 3. Files changed / created

9 files, 794 insertions, 6 deletions.

- `lib/features/partner/partner_today_schedule.dart` (new — pure WIB filtering/sorting logic)
- `lib/features/partner/partner_today_schedule_page.dart` (new — the screen)
- `test/partner_today_schedule_test.dart` (new — 11 tests)
- `supabase/migrations/0018_partner_booked_customer_names.sql` (new)
- `supabase/run-push-0018-partner-booked-customer-names.sh` (new)
- `docs/PHASE-09-laporan.md` (new)
- `lib/data/repositories/partner_repository.dart` (changed — `myBookings` now also selects `partner_id` and `partner_service_id`; added `bookedCustomerNames()`)
- `lib/app/router.dart` (changed — the `jadwal-hari-ini` route under `/partner`; `dart format` also tidied a few lines of existing admin `GoRoute` entries — only spacing/line breaks, confirmed with `git diff -w`)
- `lib/features/partner/partner_home_page.dart` (changed — the menu entry)

## 4. Privacy

Only the logged-in partner's own orders are shown (filtered by `partner_id` + today's date in WIB).

The status chip uses the default `Chip`, as in Pesanan Mitra (Partner Orders), not `SewanColors.forBookingStatus` — the analyzer in the Codespace reported `SewanColors` as unknown from the new file in `lib/features/partner/` (checked with a minimal probe file, then deleted), while the same usage in `lib/features/booking/` is normal. Contrast is still preserved because only theme colors are used.

## 5. Test + analyze

- `flutter test`: 51/51 passed (11 new today's-schedule tests + 10 saved addresses + 14 customer notifications + 10 display-settings contrast + 6 warranty contrast).
- `flutter analyze --no-fatal-infos`: 0 errors, 0 warnings (120 infos, all long-standing style/deprecation infos).
- Secret-scan of all changed files: clean.
- Commit `bec2703` ("SEWAAN: Jadwal Hari Ini (mitra)") was pushed to `main`.

## 6. Notes on execution

The Codespace stopped on its own during the first full test run (it had already reported "Remote Extension host terminated" three times) and was then restarted from the "Codespace is stopped" screen — no work was lost, and the full test run was repeated and passed 51/51.

## 7. Build + APK verification

Actions run #48494539962 SUCCEEDED in full in 8m58s: Analyze passed, Tests passed, and both APKs were built and uploaded as artifacts.

Verification was done independently from the Actions artifacts, before replacing the Release.

| APK | Size (bytes) | SHA-256 | Package | Label |
| --- | --- | --- | --- | --- |
| SEWAAN konsumen | 61,920,810 | `6090bc06e472223297de20a2d27fd9823ea25695e93dfcd20c8a1c6ec2702a62` | `com.example.sewaan` | SEWAAN |
| SEWAAN MITRA | 61,912,706 | `9d34f0bf1f667ec5849bbf576ed58f781d572da15e82e1924f732bac49ad73be` | `com.example.sewaan.mitra` | SEWAAN MITRA |

Notes: the `libapp.so` of both APKs differs from Phase 08 and between the flavors — the new code is proven to be included, and the entry points are not swapped. Both APKs have the `INTERNET` permission. The consumer icon is the new gradient S, the partner icon is still blue (5 different mipmap densities).

## 8. Release

The assets of Release `v0.1-sewaan` were replaced with these two verified APKs (file names unchanged: `sewaan-konsumen.apk` and `sewaan-mitra.apk`).

The stable links were verified WITHOUT login: both return HTTP 200, and their size and SHA-256 are exactly the same as the verified APKs.

- https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
- https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## 9. ATTENTION — TWO migrations have NOT yet entered the cloud

Migrations 0017 (the `landmark` column on saved addresses) and 0018 (customer names for partners) have not yet been pushed to the cloud. Until 0018 is run, the Jadwal Hari Ini screen still works, but customer names show as "Pelanggan".

Riki runs both with the DB password:

```sh
./supabase/run-push-0017-saved-address-landmark.sh
./supabase/run-push-0018-partner-booked-customer-names.sh
```

(One `supabase db push` command actually applies ALL pending migrations at once — so running either script pushes both; if in doubt, run both in sequence.)

## 10. Not yet tested on a device

Jadwal Hari Ini on a phone — per Riki's rule, testing on a phone is held until the whole queue is finished; Riki, do NOT download/test it yet.

## 11. Next

Laporan Mingguan Admin (Admin Weekly Report).
