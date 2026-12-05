// Deno.test RPC verify_payment_proof (0008 §15) + confirm_manual_payment
// (A-H1) + handler confirm-manual-payment.
// Dijalankan:
//   deno test --allow-all supabase/functions/confirm-manual-payment/
//
// CAKUPAN (12 kasus, sesuai penugasan P0 — diperbarui A-H1):
//  (1) bukti valid -> 200 paid; (2) bucket salah -> 422 PROOF_BUCKET_INVALID;
//  (3) path salah -> 422 PROOF_PATH_INVALID; (4) file tidak ditemukan ->
//  409 PROOF_NOT_FOUND; (5) owner salah -> 403 PROOF_OWNER_MISMATCH + log;
//  (6) bukti sudah digunakan -> 409 PROOF_ALREADY_USED; (7) booking tidak
//  cocok -> BOOKING_MISMATCH (diuji langsung pada computeRpcResult, karena
//  handler selalu menurunkan p_booking_id/p_customer_id dari DB sehingga
//  reason ini tidak dapat dipicu lewat handler — kini reason itu muncul
//  dari DALAM confirm_manual_payment); (8) RPC tidak dapat dipanggil
//  authenticated; (9) anon — keduanya DIBUKTIKAN di tes SQL
//  (R-RPC-09/R-RPC-10 untuk verify, R-CFM-03/R-CFM-04 untuk confirm,
//  GRANT); di Deno hanya proksi: handler MEMANGGIL SATU RPC confirm
//  lewat serviceClient (apikey = service role, BUKAN anon/authenticated);
//  (10) service_role berhasil; (11) RPC gagal/timeout/respons invalid ->
//  500 CONFIRM_FAILED fail-closed, tidak paid; reason tak dikenal ->
//  500 PROOF_VERIFICATION_FAILED; (12) konfirmasi tetap tidak dapat
//  menjadi paid bila verifikasi gagal (gagal dulu, perbaiki state, baru
//  berhasil — tepat satu event 'paid').
//
// BATAS MOCK: mock RPC di rpc_test_helpers.ts MENIRUKAN logika SQL dari
// state stub — BUKAN bukti RPC SQL berjalan (itu tes SQL di Postgres
// lokal) dan BUKAN bukti RPC berjalan di Cloud (butuh S-D3-cloud + uji
// confirm end-to-end). Sejak A-H1, handler TIDAK LAGI memanggil
// verify_payment_proof secara langsung: verifikasi terjadi DI DALAM
// confirm_manual_payment (computeConfirmResult memanggil computeRpcResult
// secara internal — sama seperti SQL).
import {
  assertEquals,
  assert,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  setupEnv,
  installFetchStub,
  resetStub,
  callConfirm,
  countInserts,
  stub,
  defaultPayment,
  defaultBooking,
  ADMIN_ID,
  CUSTOMER_ID,
  OTHER_CUSTOMER_ID,
  BOOKING_ID,
  PAYMENT_ID,
  PAYMENT_ID_2,
  AMOUNT,
  PROOF_PATH,
} from "./test_helpers.ts";
import {
  installRpcStub,
  resetRpcStub,
  computeRpcResult,
  setConfirmFailMode,
  setConfirmResultOverride,
  rpcCalls,
  confirmCalls,
  FAKE_SERVICE_ROLE_KEY,
  FAKE_ANON_KEY,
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

Deno.test("(1) bukti valid -> 200 paid, RPC confirm dipanggil sekali via serviceClient", async () => {
  resetAll();
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 200);
  const payment = body["payment"] as Record<string, unknown>;
  assertEquals(payment["status"], "paid");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "paid");
  // SATU RPC confirm_manual_payment, dengan parameter + apikey yang benar.
  assertEquals(confirmCalls.length, 1);
  assertEquals(confirmCalls[0].apikey, FAKE_SERVICE_ROLE_KEY);
  assertEquals(confirmCalls[0].params, {
    p_payment_id: PAYMENT_ID,
    p_admin_id: ADMIN_ID,
  });
  // Handler TIDAK LAGI memanggil verify_payment_proof secara langsung.
  assertEquals(rpcCalls.length, 0);
  assertEquals(countInserts("payment_events"), 1);
});

Deno.test("(2) bucket salah -> 422 PROOF_BUCKET_INVALID, tidak paid", async () => {
  resetAll();
  stub.objects = [
    { bucket_id: "avatars", name: PROOF_PATH, owner_id: CUSTOMER_ID },
  ];
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 422);
  assertEquals(body["code"], "PROOF_BUCKET_INVALID");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("(3) path salah -> 422 PROOF_PATH_INVALID, RPC tidak dipanggil (fail-fast lokal)", async () => {
  resetAll();
  stub.payments.set(
    PAYMENT_ID,
    defaultPayment({ proof_storage_path: "cust-1/book-1.exe" }),
  );
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 422);
  assertEquals(body["code"], "PROOF_PATH_INVALID");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  // Validasi format lokal gagal dulu — RPC tidak perlu dipanggil.
  assertEquals(confirmCalls.length, 0);
  // Cabang PROOF_PATH_INVALID di sisi RPC dibuktikan tes SQL R-RPC-03
  // (verify) dan R-CFM-10 (confirm).
});

Deno.test("(4) file tidak ditemukan -> 409 PROOF_NOT_FOUND, tidak paid", async () => {
  resetAll();
  stub.objects = [];
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 409);
  assertEquals(body["code"], "PROOF_NOT_FOUND");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("(5) owner salah -> 403 PROOF_OWNER_MISMATCH + log admin, tidak paid", async () => {
  resetAll();
  stub.objects = [
    { bucket_id: "payment_proofs", name: PROOF_PATH, owner_id: OTHER_CUSTOMER_ID },
  ];
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 403);
  assertEquals(body["code"], "PROOF_OWNER_MISMATCH");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("admin_activity_logs"), 1);
  const log = stub.inserts[0].row as Record<string, unknown>;
  assertEquals(log["action"], "confirm_manual_payment_rejected");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("(6) bukti sudah digunakan payment lain -> 409 PROOF_ALREADY_USED, tidak paid", async () => {
  resetAll();
  stub.payments.set(
    PAYMENT_ID_2,
    defaultPayment({ id: PAYMENT_ID_2, proof_storage_path: PROOF_PATH }),
  );
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 409);
  assertEquals(body["code"], "PROOF_ALREADY_USED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("(7) booking tidak cocok -> BOOKING_MISMATCH (mock RPC langsung)", () => {
  resetAll();
  // p_booking_id salah: payment milik booking lain.
  assertEquals(
    computeRpcResult({
      p_payment_id: PAYMENT_ID,
      p_booking_id: "book-lain",
      p_customer_id: CUSTOMER_ID,
    }),
    { verified: false, reason: "BOOKING_MISMATCH" },
  );
  // p_customer_id salah: booking milik customer lain.
  assertEquals(
    computeRpcResult({
      p_payment_id: PAYMENT_ID,
      p_booking_id: BOOKING_ID,
      p_customer_id: OTHER_CUSTOMER_ID,
    }),
    { verified: false, reason: "BOOKING_MISMATCH" },
  );
  // payment tidak ada.
  assertEquals(
    computeRpcResult({
      p_payment_id: "pay-tidak-ada",
      p_booking_id: BOOKING_ID,
      p_customer_id: CUSTOMER_ID,
    }),
    { verified: false, reason: "BOOKING_MISMATCH" },
  );
  // Kontrol positif: parameter benar -> verified.
  assertEquals(
    computeRpcResult({
      p_payment_id: PAYMENT_ID,
      p_booking_id: BOOKING_ID,
      p_customer_id: CUSTOMER_ID,
    }),
    { verified: true },
  );
  // Handler selalu menurunkan parameter dari DB, jadi reason ini tidak
  // dapat dipicu lewat handler — pembuktian RPC sungguhan ada di tes SQL
  // R-RPC-07.
});

Deno.test("(8) RPC tidak dapat dipanggil authenticated — handler memakai serviceClient, bukan klien user", async () => {
  resetAll();
  const { status } = await callConfirm(BODY);
  assertEquals(status, 200);
  assertEquals(confirmCalls.length, 1);
  // Panggilan RPC memakai apikey service role — BUKAN anon key dan BUKAN
  // JWT user. Penolakan GRANT untuk authenticated dibuktikan tes SQL
  // R-RPC-09 (verify) dan R-CFM-03 (confirm) di Postgres, SET SESSION
  // AUTHORIZATION authenticated.
  assertEquals(confirmCalls[0].apikey, FAKE_SERVICE_ROLE_KEY);
  assert(confirmCalls[0].apikey !== FAKE_ANON_KEY);
});

Deno.test("(9) RPC tidak dapat dipanggil anon — handler memakai serviceClient", async () => {
  resetAll();
  const { status } = await callConfirm(BODY);
  assertEquals(status, 200);
  assertEquals(confirmCalls.length, 1);
  // Sama seperti (8): bukti di level Deno adalah pemakaian serviceClient.
  // Penolakan GRANT untuk anon dibuktikan tes SQL R-RPC-10 (verify) dan
  // R-CFM-04 (confirm).
  assert(confirmCalls[0].apikey !== FAKE_ANON_KEY);
  assertEquals(confirmCalls[0].apikey, FAKE_SERVICE_ROLE_KEY);
});

Deno.test("(10) service_role berhasil memanggil RPC -> 200 paid", async () => {
  resetAll();
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 200);
  assertEquals(confirmCalls.length, 1);
  assertEquals(confirmCalls[0].apikey, FAKE_SERVICE_ROLE_KEY);
  const payment = body["payment"] as Record<string, unknown>;
  assertEquals(payment["status"], "paid");
  assertEquals(payment["confirmed_by"], ADMIN_ID);
  // Pemberian GRANT service_role yang sebenarnya dibuktikan tes SQL
  // R-RPC-11 (verify) dan R-CFM-02 (confirm).
});

Deno.test("(11) RPC gagal/timeout/respons invalid -> 500 CONFIRM_FAILED fail-closed, tidak paid", async () => {
  // (11a) PostgREST menjawab 500 atas RPC confirm.
  resetAll();
  setConfirmFailMode("http500");
  const http500 = await callConfirm(BODY);
  assertEquals(http500.status, 500);
  assertEquals(http500.body["code"], "CONFIRM_FAILED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);

  // (11b) fetch melempar (simulasi timeout/jaringan putus).
  resetAll();
  setConfirmFailMode("throw");
  const thrown = await callConfirm(BODY);
  assertEquals(thrown.status, 500);
  assertEquals(thrown.body["code"], "CONFIRM_FAILED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);

  // (11c) RPC mengembalikan respons bukan-objek -> fail-closed juga.
  resetAll();
  setConfirmFailMode("invalid");
  const invalid = await callConfirm(BODY);
  assertEquals(invalid.status, 500);
  assertEquals(invalid.body["code"], "CONFIRM_FAILED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);

  // (11d) RPC mengembalikan reason tak dikenal -> 500
  // PROOF_VERIFICATION_FAILED (kontrak lama untuk alasan verifikasi).
  resetAll();
  setConfirmResultOverride({ confirmed: false, reason: "KODE_ASING" });
  const unknown = await callConfirm(BODY);
  assertEquals(unknown.status, 500);
  assertEquals(unknown.body["code"], "PROOF_VERIFICATION_FAILED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("(12) konfirmasi gagal dulu -> tetap unpaid; setelah bukti diperbaiki -> 200, tepat satu event paid", async () => {
  resetAll();
  // Percobaan 1: file belum ada -> 409, status tetap unpaid.
  stub.objects = [];
  const first = await callConfirm(BODY);
  assertEquals(first.status, 409);
  assertEquals(first.body["code"], "PROOF_NOT_FOUND");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);

  // Pelanggan mengunggah ulang bukti (state stub diperbaiki), admin
  // mengonfirmasi lagi -> berhasil. Kegagalan verifikasi sebelumnya
  // TIDAK meninggalkan status paid / jejak 'paid' apa pun.
  stub.objects = [
    { bucket_id: "payment_proofs", name: PROOF_PATH, owner_id: CUSTOMER_ID },
  ];
  const second = await callConfirm(BODY);
  assertEquals(second.status, 200);
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "paid");
  assertEquals(countInserts("payment_events"), 1);
});

Deno.test("tambahan: amount tidak cocok -> 422 AMOUNT_MISMATCH (reason RPC)", async () => {
  resetAll();
  stub.bookings.set(BOOKING_ID, defaultBooking({ total_price: AMOUNT + 50000 }));
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 422);
  assertEquals(body["code"], "AMOUNT_MISMATCH");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
});

Deno.test("tambahan: logOwnerMismatch gagal INSERT tetap 403 + console.error terstruktur", async () => {
  resetAll();
  stub.objects = [
    { bucket_id: "payment_proofs", name: PROOF_PATH, owner_id: OTHER_CUSTOMER_ID },
  ];
  stub.failInsert = "admin_activity_logs";
  const errors: unknown[][] = [];
  const origError = console.error;
  console.error = (...args: unknown[]) => {
    errors.push(args);
  };
  try {
    const { status, body } = await callConfirm(BODY);
    assertEquals(status, 403);
    assertEquals(body["code"], "PROOF_OWNER_MISMATCH");
    assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  } finally {
    console.error = origError;
  }
  // Kegagalan pencatatan TIDAK hilang diam-diam: ada console.error
  // terstruktur (JSON berisi payment_id + reason).
  assert(errors.length >= 1, "tidak ada console.error atas gagal log");
  const logged = errors.map((a) => a.join(" ")).join("\n");
  assert(logged.includes("PROOF_OWNER_MISMATCH"));
  assert(logged.includes(PAYMENT_ID));
});
