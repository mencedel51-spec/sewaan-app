# PHASE-11B — Tanda Tangan APK Tetap (SEWAAN)

## Summary

- Both Release APKs are now signed with ONE permanent release
  keystore, stored only in GitHub Secrets. This fixes the install
  failure Riki reported on 10 Dec 2026 ("Aplikasi tidak diinstal
  karena paket ini bentrok dengan paket yang sudah ada"): the old
  Release APKs had been signed with different per-machine debug
  keystores, so Android refused to install one over the other.
- The signing-certificate SHA-256 fingerprint is now IDENTICAL in
  both APKs: `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`.
  It is also DIFFERENT from both Phase 11 debug fingerprints
  (consumer `B9:BA:13:C6:…`, partner `5E:71:C2:C4:…`) — and those
  two Phase 11 fingerprints differ from EACH OTHER, which is the
  direct proof of the original bug: the two Phase 11 APKs were
  signed with two different keys.
- No app code changed in this round: `libapp.so` is byte-identical
  to Phase 11 in both flavors. Only the signing changed, so the
  APK sizes are the same as Phase 11 and only the SHA-256 values
  differ.

## What the permanent key is

- Keystore created on 10 Dec 2026: alias `sewaan`, RSA 2048,
  type PKCS12, validity 10,000 days, DN `CN=SEWAAN, OU=SEWAAN,
  O=SEWAAN, C=ID`. Certificate valid 10 Dec 2026 → 27 Apr 2054.
- The keystore file and its passwords exist ONLY in GitHub
  Secrets, never in the repo, chat, or logs:
  - `ANDROID_KEYSTORE_BASE64`
  - `ANDROID_KEYSTORE_PASSWORD`
  - `ANDROID_KEY_ALIAS`
  - `ANDROID_KEY_PASSWORD`
- The temporary keystore/password material was deleted from
  `/tmp` after the Secrets were saved.

## Files changed

- `android/app/build.gradle.kts` — new `signingConfigs.release`
  that reads `ANDROID_KEYSTORE_PATH` /
  `ANDROID_KEYSTORE_PASSWORD` / `ANDROID_KEY_ALIAS` /
  `ANDROID_KEY_PASSWORD` (storeType `PKCS12`, only when all four
  environment variables are present). `buildTypes.release` uses
  the release config when available and otherwise falls back to
  the debug key exactly as before, so local/debug builds without
  the variables do not break.
- `.github/workflows/build-apks.yml` — new step "Restore release
  keystore" that decodes `ANDROID_KEYSTORE_BASE64` to
  `android/app/sewaan-release.keystore` before the builds, plus
  the signing environment variables on both build steps
  (consumer and partner). No other step was changed. The
  keystore file is never committed (`.gitignore` already covers
  `*.keystore`).
- `docs/PHASE-11B-laporan.md` (new) — this report.
- Signing commits: `031a2e8` (build.gradle.kts) and `9dc25c0`
  (workflow). Report commit: see "Release" below.

## How it got pushed — the scope saga (honest record)

- The signing configuration was first committed locally as
  `e707f56` (both files). The push was REJECTED by GitHub:
  "refusing to allow an OAuth App to create or update workflow
  '.github/workflows/build-apks.yml' without 'workflow' scope".
  The `gh` token on the VM only had scopes `codespace, gist,
  read:org, repo` — no `workflow` scope.
- Fix attempt via `gh auth refresh -s workflow` (device flow)
  failed TWICE: each flow expired after its 15-minute window
  because the sudo-mode email verification code from Riki never
  arrived in time (first flow) and the second device code was
  entered after expiry. The device-flow route was then abandoned
  entirely.
- Fallback that worked: the commit was split. The
  `build.gradle.kts` change alone was pushed from the VM as
  `031a2e8` (a non-workflow file, so the existing token scope
  was enough; remote head was read back and verified equal).
  The workflow change was applied through the GitHub web UI
  (4 edits, exactly matching the `e707f56` diff) and committed
  directly to main as `9dc25c0` (17 additions, 0 deletions).
- After the web edit, the workflow file was fetched and
  compared byte-for-byte with the intended version: identical,
  and the YAML validates.
- Durable lesson: **every workflow-file edit pushed from the VM
  will fail the same way until the `gh` token scope is fixed.**
  Workflow changes must go through the web UI (or a token with
  the `workflow` scope) until then. Triggering a workflow run
  (`gh workflow run`) works fine with the current token scope.

## Build + APK verification

- GitHub Actions run #48548708526 SUCCEEDED in full in 8m35s
  for commit `9dc25c0`: Analyze passed, Tests passed,
  "Restore release keystore" passed, and both APKs were built
  and uploaded as artifacts.
- Verification was done independently from the Actions
  artifacts, before replacing the Release. Signing was checked
  by parsing the APK Signature Scheme v2 block and confirming
  the X.509 certificate with OpenSSL (keytool cannot read
  v2-only signatures; these APKs carry no v1 JAR signature —
  the Phase 11 APKs also had none, so this is the established
  build behavior, not a regression).

| APK | Size | SHA-256 | Package | Label |
| --- | ---: | --- | --- | --- |
| SEWAAN (consumer) | 61,970,238 | 5b5fefb5d2a57902cf09d5efa48ebfb0210387fc06cf620135bee2157baeef27 | com.example.sewaan | SEWAAN |
| SEWAAN MITRA (partner) | 61,929,366 | a8bcafafef2ce38f924a89db8f867c5b173e27ccfc1a0a2ac86a6951816b17ca | com.example.sewaan.mitra | SEWAAN MITRA |

- Both APKs have the INTERNET, POST_NOTIFICATIONS, and
  VIBRATE permissions.
- `libapp.so` is byte-identical to Phase 11 in both flavors
  (consumer `b68051f0…`, partner `7014f15c…`), and differs
  between the two flavors — no code changed in this round, and
  the entry points are not swapped.
- The consumer icon is the gradient S; the partner icon
  remains blue (exactly 5 mipmap densities differ, same as
  Phase 11). The in-app logo asset is identical in both APKs.
- Signing-certificate SHA-256, both new APKs:
  `5A:D9:35:68:6D:68:6D:1D:C1:DF:BB:43:3E:D9:19:11:F6:84:83:FD:63:AA:68:CD:B4:3D:C6:FD:6D:02:6B:11`
  (subject/issuer `C=ID, O=SEWAAN, OU=SEWAAN, CN=SEWAAN`).
- Phase 11 fingerprints for comparison (both debug keys):
  consumer `B9:BA:13:C6:36:02:7F:16:36:FA:E6:46:03:39:49:B3:A9:57:FA:AA:12:2A:27:58:D9:D2:45:86:59:BC:DB:C6`,
  partner `5E:71:C2:C4:7A:B4:7F:83:C0:E4:A8:01:79:A8:9D:A2:4F:EC:35:5A:40:3A:F6:AD:75:F3:1A:FE:8A:9A:F9:95`.

## Release

- The assets of Release `v0.1-sewaan` were replaced with these
  two verified APKs (file names unchanged:
  `sewaan-konsumen.apk` and `sewaan-mitra.apk`).
- The stable links were verified WITHOUT login: both return
  HTTP 200, and their size and SHA-256 are exactly the same as
  the verified APKs.
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-konsumen.apk
  - https://github.com/mencedel51-spec/sewaan-app/releases/download/v0.1-sewaan/sewaan-mitra.apk

## IMPORTANT — first install over the old app

- These APKs are signed with the new permanent key, which is
  DIFFERENT from the debug keys that signed every earlier
  Release APK. Android will still refuse to install this build
  directly over an app signed with the old debug key.
- So the FIRST install of this build on a phone that already
  has the old SEWAAN / SEWAAN MITRA installed will most likely
  still require ONE uninstall first. That is expected and
  unavoidable for this one-time key change.
- After this permanent key is installed, LATER updates signed
  with the same key should install over it normally, without
  uninstalling. That is the whole point of this round.

## Checkpoint note (QRIS partial work)

- The uncommitted QRIS work left in the VM working tree by the
  paused QRIS round was saved as a checkpoint before the
  signing build, so it is not only on one machine: branch
  `wip/qris-partial`, commit `ad65db9` (8 files, 563
  insertions), remote head verified equal. It is NOT in `main`
  and was NOT included in this build. The QRIS round can
  continue from that branch later.

## ATTENTION — THREE migrations have STILL NOT entered the cloud

- Migrations 0017 (landmark column on saved addresses), 0018
  (customer names for partners), and 0019 (kind
  `'support_partner'` for the partner Bantuan thread) have not
  yet been pushed to the cloud. Nothing in this round changes
  that; the pending list is unchanged from Phase 11.
- One push applies all pending migrations at once, so Riki runs
  a single command with the DB password:

```sh
./supabase/run-push-0017-saved-address-landmark.sh
```

## Not yet tested on a device

- The new signed APKs have not been installed on a phone in
  this round. The install-over-old-app behavior above is the
  Android rule for a key change, not a device test. Riki's
  install attempt is the first live check.

## Next

- Perbaikan Detail pesanan mitra, lalu hapus banner Beranda,
  lalu QRIS, lalu pin lokasi di checkout, lalu KONTRAKAN.
