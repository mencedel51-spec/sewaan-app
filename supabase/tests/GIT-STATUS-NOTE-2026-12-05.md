# Catatan status git — SEWAAN (5 Des 2026, P2)

Dokumen ini HANYA mencatat fakta status git. BUKAN persetujuan commit.
Commit TIDAK diotorisasi dalam tugas ini — jangan commit berdasarkan file
ini.

## Baseline terakhir

- Commit terakhir: `72eb976` — "SEWAAN Phase 3: backend + database scaffold".
- Sejak commit itu, SELURUH pekerjaan hardening Phase 2 hidup sebagai
  perubahan working-tree (tracked yang dimodifikasi) dan file untracked.
  TIDAK ADA commit perantara, TIDAK ADA snapshot baseline untuk
  pekerjaan di bawah ini.

## File migrasi tanpa baseline commit

- `supabase/migrations/0007_tile_rate_limits.sql` — UNTRACKED sejak
  commit `72eb976`. Tidak ada versi 0007 yang pernah di-commit; tidak ada
  cara `git diff`/`git show` untuk membandingkan revisinya dengan versi
  yang sudah ditinjau. Seluruh remediasi yang menyentuh 0007 (mis. pin
  `search_path` `check_tile_rate_limit`) hidup hanya di working tree.
- `supabase/migrations/0008_security_remediation.sql` — UNTRACKED sejak
  commit `72eb976`. Sama: tidak ada baseline commit untuk 0008; audit
  independen 5 Des 2026 bekerja atas working-tree changes, bukan atas
  commit.

## File tes tanpa baseline commit (untracked sejak 72eb976)

- `supabase/tests/test_security_0008.sql` (97 -> 121 uji selama ronde ini)
- `supabase/tests/test_gate_proof.sh`
- `supabase/tests/test_idempotency_0008.sh`
- `supabase/tests/test_concurrency_proof_path.sh`
- `supabase/tests/test_concurrency_booking_code.sh`
- `supabase/tests/test_rpc_verify_proof.sql`
- `supabase/tests/gates.sh` (baru, P2 — gerbang bersama runner)
- `supabase/tests/PG17-AUDIT-0008.md`
- `supabase/tests/P2-P3-REPORT-2026-12-05.md`
- `supabase/tests/COMMISSION-AUTHORITY-2026-12-05.md`
- `supabase/functions/confirm-manual-payment/test_helpers.ts`
- `supabase/functions/confirm-manual-payment/confirm_manual_payment_test.ts`
- `supabase/functions/confirm-manual-payment/rpc_test_helpers.ts`
- `supabase/functions/confirm-manual-payment/verify_proof_rpc_test.ts`
- `supabase/functions/confirm-manual-payment/confirm_handler_failure_modes_test.ts` (baru, P2)
- `supabase/functions/admin-set-role/test_helpers.ts` (baru, P2)
- `supabase/functions/admin-set-role/admin_set_role_test.ts` (baru, P2)
- `supabase/functions/tile-proxy/`, `supabase/functions/tile-token/`
- `supabase/functions/_shared/rate_limit.ts`, `tile_validate.ts`, `token.ts`

## File tracked yang dimodifikasi (working-tree changes, belum commit)

- `supabase/functions/confirm-manual-payment/index.ts` (P0 — RPC
  `verify_payment_proof`)
- `supabase/functions/admin-set-role/index.ts` (P2 — perbaikan error)
- `supabase/tests/run_local_tests.sh` (P2 — gerbang bersama + langkah
  gate-proof/idempotensi)
- `supabase/tests/setup_stubs.sql`
- `supabase/tests/test_functional.sql`
- `supabase/tests/test_rls.sql`
- `lib/data/models/partner.dart`

## Implikasi

1. `git diff` untuk file untracked di atas TIDAK MENAMPILKAN APA PUN —
   jangan menyimpulkan "tidak ada perubahan" dari diff yang kosong.
2. Sebelum `db push` pertama ke Cloud, buat SATU commit baseline berisi
   keadaan repo yang sudah diaudit (butuh persetujuan Riki yang
   eksplisit — di luar tugas ini).
3. Audit independen berikutnya harus mencatat hash commit baseline itu
   agar remediasi dapat dilacak per commit, bukan per working tree.
