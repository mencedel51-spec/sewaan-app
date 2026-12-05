// Deno.test confirm-manual-payment — MODE GAGAL HANDLER (P2, 5 Des 2026;
// diperbarui A-H1, FASE 1).
// Menguji terhadap KONTRAK RPC public.confirm_manual_payment (§ baru 0008):
// handler memanggil svc.rpc('confirm_manual_payment', {p_payment_id,
// p_admin_id}) SATU KALI dan memetakan hasilnya fail-closed. Verifikasi
// bukti, UPDATE paid, dan pencatatan jejak kini terjadi DI DALAM RPC —
// handler TIDAK LAGI memanggil verify_payment_proof, TIDAK LAGI PATCH
// payments, dan TIDAK LAGI INSERT jejak (kecuali logOwnerMismatch untuk
// PROOF_OWNER_MISMATCH).
// File ini memakai test_helpers.ts (installFetchStub) + rpc_test_helpers.ts
// (installRpcStub) — sakelar mock mode-gagal RPC confirm
// (setConfirmFailMode / setConfirmResultOverride) + callConfirmRaw +
// runWithoutServiceKey tinggal di sana/di test_helpers.ts.
// Yang diuji di sini: handler TIDAK PERNAH mengklaim sukses bila satu
// lapis gagal (RPC, JSON, konfigurasi) — status tetap unpaid dan tidak
// ada jejak 'paid'. Kegagalan INSERT jejak di dalam RPC kini ATOMIK
// (status tetap unpaid), bukan lagi CONFIRM_LOGGED_INCOMPLETE.
// Dijalankan:
//   deno test --allow-all supabase/functions/confirm-manual-payment/
import {
  assertEquals,
  assert,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  setupEnv,
  installFetchStub,
  resetStub,
  callConfirm,
  callConfirmRaw,
  runWithoutServiceKey,
  countInserts,
  stub,
  PAYMENT_ID,
} from "./test_helpers.ts";
import {
  installRpcStub,
  resetRpcStub,
  confirmCalls,
  setConfirmFailMode,
  setConfirmResultOverride,
} from "./rpc_test_helpers.ts";

setupEnv();
installFetchStub();
installRpcStub();

const BODY = { payment_id: PAYMENT_ID };

/** Reset stub + state RPC sebelum tiap kasus. */
function resetAll(): void {
  resetStub();
  resetRpcStub();
}

Deno.test("kontrol: tanpa sakelar, RPC confirm sukses -> 200 paid", async () => {
  resetAll();
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 200);
  assertEquals((body["payment"] as Record<string, unknown>)["status"], "paid");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "paid");
  assertEquals(countInserts("payment_events"), 1);
  assertEquals(confirmCalls.length, 1);
});

Deno.test("RPC gagal (HTTP 500) -> 500 CONFIRM_FAILED, tidak paid", async () => {
  resetAll();
  setConfirmFailMode("http500");
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 500);
  assertEquals(body["code"], "CONFIRM_FAILED");
  // Fail-closed: status tetap unpaid, tidak ada jejak 'paid', tidak ada
  // UPDATE yang dikirim (handler tidak lagi UPDATE sama sekali).
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
  assertEquals(countInserts("admin_activity_logs"), 0);
  assertEquals(countInserts("notifications"), 0);
  assertEquals(confirmCalls.length, 1, "RPC confirm tetap dipanggil sekali");
  assert(
    !stub.requests.some((r) => r.startsWith("PATCH /rest/v1/payments")),
    "UPDATE tidak boleh dikirim (handler tidak lagi PATCH)",
  );
  // Pesan ke klien generik — bukan pesan mentah stub.
  assert(!(body["error"] as string).includes("STUB_RPC_FAILED"));
  assertEquals(body["error"], "Gagal mengonfirmasi pembayaran");
});

Deno.test("RPC timeout (fetch reject) -> 500 CONFIRM_FAILED fail-closed, tidak paid", async () => {
  resetAll();
  setConfirmFailMode("throw");
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 500);
  assertEquals(body["code"], "CONFIRM_FAILED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
  assertEquals(countInserts("admin_activity_logs"), 0);
  assert(
    !stub.requests.some((r) => r.startsWith("PATCH /rest/v1/payments")),
    "UPDATE tidak boleh dikirim bila RPC timeout",
  );
});

Deno.test("RPC respons bukan-objek -> 500 CONFIRM_FAILED fail-closed, tidak paid", async () => {
  resetAll();
  setConfirmFailMode("invalid");
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 500);
  assertEquals(body["code"], "CONFIRM_FAILED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("INSERT jejak gagal di dalam RPC -> 500 CONFIRM_FAILED ATOMIK, tidak paid", async () => {
  // A-H1: kegagalan pencatatan kini membatalkan SELURUH transaksi RPC.
  // Dulu (handler lama): 500 CONFIRM_LOGGED_INCOMPLETE dengan status
  // SUDAH paid. Kini: status tetap unpaid, TIDAK ADA jejak 'paid' —
  // admin bisa mencoba lagi dengan aman.
  for (
    const table of ["payment_events", "admin_activity_logs", "notifications"] as const
  ) {
    resetAll();
    stub.failInsert = table;
    // RPC confirm HARUS dipanggil dulu (verifikasi lolos, lalu INSERT
    // jejak gagal di dalam RPC).
    const { status, body } = await callConfirm(BODY);
    assertEquals(confirmCalls.length, 1, table);
    assertEquals(status, 500, table);
    assertEquals(body["code"], "CONFIRM_FAILED", table);
    assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid", table);
    assertEquals(countInserts("payment_events"), 0, table);
    assertEquals(countInserts("admin_activity_logs"), 0, table);
    assertEquals(countInserts("notifications"), 0, table);
    assert(!(body["error"] as string).includes("STUB"), table);
    assertEquals(body["error"], "Gagal mengonfirmasi pembayaran", table);
  }
});

Deno.test("JSON body tidak valid -> 400 INVALID_JSON, tidak paid", async () => {
  resetAll();
  const { status, body } = await callConfirmRaw("{bukan json");
  assertEquals(status, 400);
  assertEquals(body["code"], "INVALID_JSON");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
  // RPC tidak boleh dipanggil bila body saja tidak bisa dibaca.
  assertEquals(confirmCalls.length, 0);
  assertEquals(
    stub.requests.filter((r) => r.includes("/rest/v1/rpc/")).length,
    0,
  );
});

Deno.test("SERVER_MISCONFIGURED (service key tidak ada) -> 500 tanpa bocor detail", async () => {
  resetAll();
  const { status, body } = await runWithoutServiceKey(() => callConfirm(BODY));
  assertEquals(status, 500);
  assertEquals(body["code"], "SERVER_MISCONFIGURED");
  // Pesan generik; nama env maupun nilai key palsu TIDAK BOLEH bocor.
  assertEquals(body["error"], "Kesalahan konfigurasi server");
  assert(!(body["error"] as string).includes("SUPABASE_SERVICE_ROLE_KEY"));
  assert(!(body["error"] as string).includes("TEST_ONLY_FAKE"));
  assert(!(JSON.stringify(body)).includes("TEST_ONLY_FAKE"));
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("anti-reuse gagal (RPC PROOF_ALREADY_USED) -> 409, tidak paid", async () => {
  resetAll();
  setConfirmResultOverride({ confirmed: false, reason: "PROOF_ALREADY_USED" });
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 409);
  assertEquals(body["code"], "PROOF_ALREADY_USED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
  assert(
    !stub.requests.some((r) => r.startsWith("PATCH /rest/v1/payments")),
    "UPDATE tidak boleh dikirim bila bukti sudah dipakai",
  );
});

Deno.test("reason RPC tak dikenal -> 500 PROOF_VERIFICATION_FAILED fail-closed", async () => {
  resetAll();
  setConfirmResultOverride({ confirmed: false, reason: "KODE_ASING" });
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 500);
  assertEquals(body["code"], "PROOF_VERIFICATION_FAILED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("RPC NOT_ADMIN -> 403 FORBIDDEN, tidak paid", async () => {
  resetAll();
  setConfirmResultOverride({ confirmed: false, reason: "NOT_ADMIN" });
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 403);
  assertEquals(body["code"], "FORBIDDEN");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("RPC PAYMENT_ALREADY_PROCESSED -> 409 (race antar dua admin)", async () => {
  resetAll();
  setConfirmResultOverride({ confirmed: false, reason: "PAYMENT_ALREADY_PROCESSED" });
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 409);
  assertEquals(body["code"], "PAYMENT_ALREADY_PROCESSED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("RPC PAYMENT_NOT_FOUND -> 404 (race: payment dihapus)", async () => {
  resetAll();
  setConfirmResultOverride({ confirmed: false, reason: "PAYMENT_NOT_FOUND" });
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 404);
  assertEquals(body["code"], "PAYMENT_NOT_FOUND");
  assertEquals(countInserts("payment_events"), 0);
});
