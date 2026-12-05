// SEWAAN — Deno.test request-payout: flag deteksi E-H1
// (unpaid_commission_detected) + regresi perilaku payout yang sudah ada.
//
// Dijalankan:
//   deno test --allow-all supabase/functions/request-payout/
//
// YANG DIUJI DI SINI (E-H1, deteksi saja — BUKAN penolakan):
//   * payment 'paid' ada       -> 200, payout TETAP jalan,
//     unpaid_commission_detected === false.
//   * tidak ada payment 'paid' -> 200, payout TETAP jalan (tidak ditolak),
//     unpaid_commission_detected === true.
//   * tidak ada payment sama sekali -> sama seperti di atas (flag true).
//   * pemeriksaan payment gagal -> 200, payout TETAP jalan,
//     unpaid_commission_detected === null (tidak diketahui, bukan "paid").
// REGRESI (perilaku lama tidak berubah):
//   * komisi sudah requested -> 409, tanpa flag di respons error.
//   * bukan admin -> 403.
//
// BATASAN MOCK (lihat test_helpers.ts): stub membuktikan handler mengirim
// query yang benar dan bereaksi benar atas hasilnya — BUKAN bukti perilaku
// Cloud. Xendit di sini dijawab stub, bukan jaringan nyata (SIMULASI).

import {
  assertEquals,
  assertExists,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  COMMISSION_ID,
  installFetchStub,
  resetStub,
  setupEnv,
  stub,
  callPayout,
} from "./test_helpers.ts";

setupEnv();
installFetchStub();

Deno.test("E-H1: payment paid ada -> 200, flag false, payout jalan", async () => {
  resetStub(); // default: payments = [{paid}]
  const { status, body } = await callPayout({ commission_id: COMMISSION_ID });
  assertEquals(status, 200);
  assertEquals(body.payout_status, "requested");
  assertEquals(body.unpaid_commission_detected, false);
  assertEquals(
    stub.commissions.get(COMMISSION_ID)?.payout_status,
    "requested",
  );
});

Deno.test("E-H1: hanya payment unpaid -> 200 (TETAP dicairkan), flag true", async () => {
  resetStub();
  stub.payments = [{ id: "pay-1", booking_id: "book-1", status: "unpaid" }];
  const { status, body } = await callPayout({ commission_id: COMMISSION_ID });
  assertEquals(status, 200);
  assertEquals(body.payout_status, "requested");
  assertEquals(body.unpaid_commission_detected, true);
  assertEquals(
    stub.commissions.get(COMMISSION_ID)?.payout_status,
    "requested",
  );
});

Deno.test("E-H1: tidak ada payment sama sekali -> 200, flag true", async () => {
  resetStub();
  stub.payments = [];
  const { status, body } = await callPayout({ commission_id: COMMISSION_ID });
  assertEquals(status, 200);
  assertEquals(body.payout_status, "requested");
  assertEquals(body.unpaid_commission_detected, true);
});

Deno.test("E-H1: pemeriksaan payment gagal -> 200, flag null (tidak diketahui)", async () => {
  resetStub();
  stub.failPaymentsCheck = true;
  const { status, body } = await callPayout({ commission_id: COMMISSION_ID });
  assertEquals(status, 200);
  assertEquals(body.payout_status, "requested");
  assertEquals(body.unpaid_commission_detected, null);
});

Deno.test("regresi: komisi sudah requested -> 409 (perilaku lama)", async () => {
  resetStub();
  stub.commissions.get(COMMISSION_ID)!.payout_status = "requested";
  const { status } = await callPayout({ commission_id: COMMISSION_ID });
  assertEquals(status, 409);
});

Deno.test("regresi: bukan admin -> 500 (perilaku lama: requireRole melempar ke catch-all)", async () => {
  // CATATAN: handler request-payout yang asli TIDAK membedakan 401/403
  // seperti confirm-manual-payment — getAuthedUser/requireRole yang
  // melempar ditangkap catch-all menjadi 500. Tes ini mengunci perilaku
  // lama tersebut (bukan memperbaikinya — itu di luar cakupan E-H1).
  resetStub();
  stub.profileRole = "customer";
  const { status } = await callPayout({ commission_id: COMMISSION_ID });
  assertEquals(status, 500);
});

Deno.test("regresi: flag E-H1 tercatat di respons sukses (bukan error)", async () => {
  resetStub();
  stub.payments = [{ id: "pay-1", booking_id: "book-1", status: "paid" }];
  const { status, body } = await callPayout({ commission_id: COMMISSION_ID });
  assertEquals(status, 200);
  assertExists(body.unpaid_commission_detected);
  assertEquals(typeof body.unpaid_commission_detected, "boolean");
});

// CATATAN: restoreFetch() TIDAK dipanggil di sini — pemanggilan top-level
// akan dieksekusi saat import (sebelum tes berjalan) dan mematikan stub.
// Stub tetap aktif selama proses deno test ini.
