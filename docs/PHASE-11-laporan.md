# PHASE-11 — Tombol Butuh Bantuan (SEWAAN)

## Summary

- One tap from an ACTIVE order screen now opens Chat Bantuan to the
  admin — for the customer in SEWAAN and for the partner in SEWAAN
  MITRA.
- Customer: a "Butuh Bantuan" button on the order detail page
  (`BookingDetailPage`), visible only while the order is active
  (`pending`, `accepted`, `on_the_way`, `in_progress`). One tap opens
  the customer's existing support thread (`/customer/chat/bantuan`).
- Partner: a "Butuh Bantuan" button on each active order card in the
  partner orders list (`PartnerOrdersPage`). One tap opens the
  partner's own support thread (`/partner/chat/bantuan`).
- No automatic message is sent when the button is tapped — the thread
  simply opens, and the user writes the message. This matches the
  existing customer Bantuan flow (open thread, no auto-message).
- Completed/cancelled orders do not show the button (complaints go
  through Pengaduan); rejected/disputed orders do not show it either.

## Schema decision

- **Migration 0019 is needed — but only for the partner side.**
  The customer side reuses the existing `support` conversation
  (migration 0009) and needs no schema change.
- Why the partner could not reuse `support`: migration 0009 forces
  `partner_id IS NULL` on `support` rows
  (`conversations_support_has_no_partner`), keeps one support thread
  per `customer_id`, and the `chat_messages_insert_participant` RLS
  policy only lets a partner send with `sender_role='partner'` when
  `partner_id = auth.uid()` — always NULL on a `support` row. A
  partner could neither read nor write in a `support` conversation.
- Migration 0019 (`supabase/migrations/0019_partner_support_chat.sql`)
  adds a new conversation kind, `'support_partner'` — one Bantuan
  thread per partner, parallel to one `'support'` thread per customer:
  - the `kind` check constraint is widened to
    `('support', 'partner', 'support_partner')` (constraint name
    verified against the live cloud database:
    `conversations_kind_check`);
  - a new check requires `partner_id IS NOT NULL` for
    `'support_partner'` rows;
  - a new unique index keeps one `'support_partner'` thread per
    `partner_id`.
  - a thread row uses `customer_id` = the partner's own user id and
    `partner_id` = the same id, `booking_id` NULL. Because
    `customer_id = auth.uid()`, the RLS policies that already exist
    (insert/select/update on `conversations`, insert/select on
    `chat_messages`) already allow the partner — the partner sends as
    `sender_role='partner'` because `partner_id = auth.uid()`, and the
    admin reads/replies through `is_admin()`. **No RLS policy change
    was needed in this migration.**
  - the thread is private between the partner and the admin. A user
    who is both customer and partner keeps a separate `'support'`
    thread, because the kind differs.
- App-side changes for the partner thread:
  - `ChatService.openPartnerSupportConversation()` — find-or-create,
    mirroring `openSupportConversation()`, including the `23505`
    race retry;
  - `ChatService.fetchConversation()` — a `'support_partner'` thread
    shows the title "Bantuan" to its owner and the partner's name to
    the admin;
  - `ChatService.listConversations(forAdmin: true)` — the admin
    Bantuan list now includes kinds `('support', 'support_partner')`,
    so partner help requests appear in Chat Bantuan and count toward
    the admin unread badge;
  - `ChatThreadPage` — new `openPartnerSupport` parameter; the empty
    state greets a partner with "Halo, mitra Sewan! Ada yang bisa
    kami bantu?";
  - router — new route `/partner/chat/bantuan`. It is listed BEFORE
    `/partner/chat` on purpose: go_router matches routes in order,
    and the `:conversationId` child under `chat` would otherwise
    capture `bantuan` as a conversation id.
- `supabase/run-push-0019-partner-support-chat.sh` was created
  following the 0017/0018 script pattern. It was NOT run.

## Files changed

- `lib/features/booking/order_help.dart` (new) — pure-Dart logic:
  `activeOrderStatuses`, `shouldShowHelpButton()`,
  `helpChatRouteFor()`.
- `test/help_button_test.dart` (new) — 5 tests for the visibility
  logic and the two chat routes.
- `lib/features/booking/booking_detail_page.dart` — "Butuh Bantuan"
  button on the order detail page (active orders only), route picked
  by flavor.
- `lib/features/partner/partner_orders_page.dart` — "Butuh Bantuan"
  button on each active order card, opening
  `/partner/chat/bantuan`.
- `lib/features/chat/chat_service.dart` —
  `openPartnerSupportConversation()`, `fetchConversation()` title for
  `'support_partner'`, admin list includes `'support_partner'`.
- `lib/features/chat/chat_thread_page.dart` — `openPartnerSupport`
  parameter and partner greeting in the empty state.
- `lib/app/router.dart` — `/partner/chat/bantuan` route (before
  `/partner/chat`, see above).
- `supabase/migrations/0019_partner_support_chat.sql` (new) —
  migration 0019.
- `supabase/run-push-0019-partner-support-chat.sh` (new) — push
  script, not run.
- `docs/PHASE-11-laporan.md` (new) — this report.
- 9 files in commit `e73328b`, +267/−6.

## Privacy

- A partner's Bantuan thread is visible only to that partner and to
  the admin. Other customers cannot see it (they are not
  participants), and the customer's own `'support'` thread is a
  separate row.
- The customer button reuses the existing support thread; nothing
  about who can read it changed.
- No phone numbers or addresses are shown by this feature.

## Test + analyze

- `flutter test` (all tests): 67 passed, 0 failed (5 new in
  `test/help_button_test.dart`: button visible on active statuses,
  hidden on completed/cancelled/rejected/disputed/unknown statuses,
  and the correct chat route for customer and partner).
- `flutter analyze --no-fatal-infos`: 0 errors, 0 warnings. 121 info
  issues remain repo-wide (pre-existing, e.g. the `material.dart`
  deprecation that affects every file); the count is unchanged from
  the Phase 10 baseline.
- Secret-scan on the changed files (JWT `eyJ`, `ghp_` / `github_pat_`,
  `BEGIN PRIVATE KEY`, `.env`, `.pem`, `.jks`, password assignments):
  clean — no secret found and nothing removed. The push script only
  contains a hidden password *prompt* (same as the existing push
  scripts); it stores no password.
- All new text uses theme widgets/colors only (OutlinedButton, theme
  text styles), so contrast holds in light and dark mode like the
  other buttons in the same screens.

## Notes on execution

- This round was done from the VM, NOT from the Codespace. The
  "organic trout" Codespace stopped by itself on 10 Dec 2026 at
  ~15:26 WIB and GitHub refuses to restart it (402 billing /
  spending-limit issue — the $1 limit Riki set that morning is most
  likely exhausted). No code was lost; the VM clone was already at
  `0749d33`, clean.
- Flutter 3.50.2 in the VM (`/home/hatch/flutter`, added to `PATH`),
  repo at `/home/hatch/workspace/sewaan-app-vm`. `flutter pub get` /
  `analyze` / `test` on this VM copy were explicitly approved by Riki.
- No APK was built in the VM (`flutter build apk` is blocked here by
  the Java/Gradle network restriction); the APK build runs in GitHub
  Actions (`.github/workflows/build-apks.yml`).
- The first commit attempt failed because the VM clone had no git
  identity configured (`unable to auto-detect email address`). The
  local repo identity was set to the same author as all previous
  commits (`mencedel51-spec <mencedel51@gmail.com>`, local config
  only, no `--global`), then the commit succeeded. Nothing else
  changed.
- No migration push script was run. Billing/limits were not touched.
  The Codespace was not touched.

## Known issue found (not fixed in this round)

- Partner order-detail navigation is broken in the current code, and
  it predates this round: `PartnerOrdersPage` pushes `/booking/:id`
  and `PartnerTodaySchedulePage` pushes `/pesanan/:id`, but the router
  defines neither route (only `/customer/pesanan/:id` exists), and
  `BookingRepository.getBookingById()` is scoped to
  `customer_id = <logged-in user>`, so it cannot load a partner's
  order. Tapping "Detail" on a partner order card, or tapping a row
  in Jadwal Hari Ini, currently lands on the "page not found" error
  screen. That is why the partner "Butuh Bantuan" button was placed
  on the orders-list cards (which do work) instead of only on the
  detail page. Fixing partner detail navigation needs a
  partner-scoped booking fetch plus a route, and is left for a
  separate decision — it was not part of this round.

## Build + APK verification

- GitHub Actions run #48527621871 SUCCEEDED in full in 8m28s: Analyze passed, Tests passed, and both APKs were built and uploaded as artifacts.
- Verification was done independently from the Actions artifacts, before replacing the Release.

| APK | Size | SHA-256 | Package | Label |
| --- | --- | ---: | --- | --- |
| SEWAAN (consumer) | 61,970,238 | a36c653bea122cb6a82dc3bdeb1436f1b6be926fa47381653008f8789639dfd1 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 61,929,366 | 1ebec2df8f48d05d7918f0b93f36d6abc50755328bfc567400842c683e0d302f | com.example.sewaan.mitra | SEWAAN MITRA |

- `libapp.so` differs from Phase 10 in both APKs, and differs between the two flavors — the new code is proven to be included, and the entry points are not swapped. (The partner APK happens to have the same byte size as Phase 10, but its SHA-256 and `libapp.so` both differ, so it is a new build.)
- Both APKs have the INTERNET permission.
- The consumer icon is the new gradient S; the partner icon remains blue (5 different mipmap densities).

## Release

- The assets of Release `v0.1-sewaan` were replaced with these two verified APKs (file names unchanged: `sewaan-konsumen.apk` and `sewaan-mitra.apk`).
- The stable links were verified WITHOUT login: both return HTTP 200, and their size and SHA-256 are exactly the same as the verified APKs.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## ATTENTION — THREE migrations have STILL NOT entered the cloud

- Migrations 0017 (landmark column on saved addresses), 0018
  (customer names for partners), and 0019 (kind `'support_partner'`
  for the partner Bantuan thread) have not yet been pushed to the
  cloud. This round adds 0019 to the pending list.
- Until 0019 is run, the partner "Butuh Bantuan" button will fail to
  open the chat (the new kind is rejected by the database
  constraint). The customer button is not affected by 0019. Until
  0017 is run, saving a patokan in a saved address fails; until 0018
  is run, customer names in Jadwal Hari Ini show as "Pelanggan".
- One push applies all pending migrations at once, so Riki runs a
  single command with the DB password:

```sh
./supabase/run-push-0017-saved-address-landmark.sh
```

## Not yet tested on a device

- Tombol Butuh Bantuan on a phone (both flavors) — verified by unit
  tests and analyze only; no on-device run was done in this round.
  The partner button's end-to-end chat open also depends on
  migration 0019 being pushed first (see above).

## Next

- Pembayaran QRIS, lalu pin lokasi di checkout.
