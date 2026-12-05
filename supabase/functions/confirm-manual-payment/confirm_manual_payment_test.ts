// Deno.test confirm-manual-payment (handler, mock Supabase di level fetch).
// TIDAK ADA jaringan nyata dan TIDAK ADA Edge Function sungguhan / deploy
// dalam test ini. Dijalankan:
//   deno test --allow-all supabase/functions/confirm-manual-payment/
//
// CATATAN KONKURENSI (kasus "dua admin mengonfirmasi bersamaan"):
// Mock RPC di rpc_test_helpers.ts MENIRUKAN semantik SATU transaksi RPC
// confirm_manual_payment: computeConfirmResult memeriksa status
// mock-payment lalu menulis (paid + jejak) dalam SATU segmen sinkron
// tanpa await di antaranya, sehingga RPC kedua atas payment yang sama
// melihat status 'paid' dan mengembalikan PAYMENT_ALREADY_PROCESSED —
// persis seperti Postgres (SELECT ... FOR UPDATE + UPDATE ... WHERE
// status IN (...)). Test ini membuktikan: (a) handler memanggil SATU
// RPC confirm_manual_payment (di-assert lewat confirmCalls); (b)
// handler TIDAK LAGI mengirim PATCH payments; (c) handler fail-closed
// atas reason PAYMENT_ALREADY_PROCESSED (409, tepat satu event 'paid').
// Yang TIDAK dibuktikan mock ini: serialisasi antar dua koneksi Postgres
// nyata. Bukti itu ada di tes SQL /tmp/phase1/a-h1-tests.sql (R-CFM-07)
// + skrip dua sesi /tmp/phase1/a-h1-concurrency.sh.
//
// CATATAN RPC (A-H1, FASE 1): konfirmasi kini lewat SATU RPC
// confirm_manual_payment, BUKAN lagi RPC verify_payment_proof + UPDATE
// terpisah. Mock RPC ada di rpc_test_helpers.ts (computeConfirmResult
// meniru urutan validasi SQL dari state stub, dan memanggil
// computeRpcResult secara internal untuk verifikasi bukti — sama seperti
// SQL memanggil verify_payment_proof). Perubahan perilaku yang disengaja
// vs handler lama:
//  - TIDAK ADA lagi PATCH /rest/v1/payments dari handler.
//  - Kode race berubah: PAYMENT_ALREADY_CONFIRMED -> PAYMENT_ALREADY_PROCESSED.
//  - Kegagalan pencatatan audit di dalam RPC bersifat ATOMIK (status
//    tetap unpaid, 500 CONFIRM_FAILED) — CONFIRM_LOGGED_INCOMPLETE
//    sudah pensiun (tidak ada lagi keadaan "sudah paid tapi jejak
//    tidak lengkap").
//  - RPC verify_payment_proof TIDAK LAGI dipanggil handler (rpcCalls
//    harus 0); verifikasi bukti terjadi DI DALAM confirm_manual_payment.
import {
  assertEquals,
  assert,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import { handleConfirmManualPayment, validateProofPath } from "./index.ts";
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
  rpcCalls,
  confirmCalls,
  setConfirmResultOverride,
  FAKE_SERVICE_ROLE_KEY,
} from "./rpc_test_helpers.ts";

setupEnv();
installFetchStub();
installRpcStub();

const BODY = { payment_id: PAYMENT_ID };

Deno.test("happy path: konfirmasi berhasil, jejak audit lengkap", async () => {
  resetStub();
  resetRpcStub();
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 200);
  const payment = body["payment"] as Record<string, unknown>;
  assertEquals(payment["status"], "paid");
  assertEquals(payment["confirmed_by"], ADMIN_ID);
  assertEquals(typeof payment["paid_at"], "string");
  assertEquals(body["confirmed_by"], ADMIN_ID);
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "paid");

  // Tepat satu event 'paid', satu log admin, satu notifikasi.
  assertEquals(countInserts("payment_events"), 1);
  assertEquals(countInserts("admin_activity_logs"), 1);
  assertEquals(countInserts("notifications"), 1);

  // (9) Jejak audit memuat bukti terverifikasi.
  const ev = stub.inserts.find((i) => i.table === "payment_events")!
    .row as Record<string, unknown>;
  assertEquals(ev["event_type"], "paid");
  const payload = ev["raw_payload"] as Record<string, unknown>;
  assertEquals(payload["proof_verified"], true);
  assertEquals(payload["proof_bucket"], "payment_proofs");
  assertEquals(payload["proof_owner_id"], CUSTOMER_ID);
  assertEquals(payload["proof_storage_path"], PROOF_PATH);
  const log = stub.inserts.find((i) => i.table === "admin_activity_logs")!
    .row as Record<string, unknown>;
  const detail = log["detail"] as Record<string, unknown>;
  assertEquals(detail["proof_verified"], true);
  assertEquals(detail["proof_bucket"], "payment_proofs");
  assertEquals(detail["proof_owner_id"], CUSTOMER_ID);

  // (A-H1) TIDAK ADA lagi PATCH payments dari handler — UPDATE hidup di
  // dalam RPC.
  assertEquals(
    stub.requests.filter((r) => r.startsWith("PATCH /rest/v1/payments")).length,
    0,
    "handler tidak boleh lagi PATCH payments",
  );
  assertEquals(
    stub.requests.filter((r) => r.startsWith("POST /rest/v1/payment_events")).length,
    0,
    "handler tidak boleh lagi INSERT payment_events langsung",
  );
  assertEquals(
    stub.requests.filter((r) => r.startsWith("POST /rest/v1/admin_activity_logs")).length,
    0,
    "handler tidak boleh lagi INSERT admin_activity_logs langsung",
  );
  assertEquals(
    stub.requests.filter((r) => r.startsWith("POST /rest/v1/notifications")).length,
    0,
    "handler tidak boleh lagi INSERT notifications langsung",
  );

  // (A-H1) SATU panggilan RPC confirm_manual_payment, lewat serviceClient
  // (apikey = service role), parameter benar.
  assertEquals(confirmCalls.length, 1);
  assertEquals(confirmCalls[0].apikey, FAKE_SERVICE_ROLE_KEY);
  assertEquals(confirmCalls[0].params, {
    p_payment_id: PAYMENT_ID,
    p_admin_id: ADMIN_ID,
  });
  assert(
    stub.requests.some((r) =>
      r.startsWith("POST /rest/v1/rpc/confirm_manual_payment")
    ),
    "tidak ada panggilan RPC confirm_manual_payment",
  );
  // RPC verify_payment_proof TIDAK LAGI dipanggil handler — verifikasi
  // terjadi DI DALAM confirm_manual_payment.
  assertEquals(rpcCalls.length, 0);
  assertEquals(
    stub.requests.filter((r) => r.includes("/rest/v1/rpc/verify_payment_proof")).length,
    0,
    "handler tidak boleh lagi memanggil verify_payment_proof langsung",
  );
  assertEquals(
    stub.requests.filter((r) => r.includes("/rest/v1/objects")).length,
    0,
    "handler tidak boleh lagi query storage.objects langsung",
  );
});

Deno.test("bukti kosong (NULL) -> 422 PROOF_REQUIRED, status tetap unpaid", async () => {
  resetStub();
  resetRpcStub();
  stub.payments.set(PAYMENT_ID, defaultPayment({ proof_storage_path: null }));
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 422);
  assertEquals(body["code"], "PROOF_REQUIRED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
  // Fail-fast lokal: RPC tidak dipanggil bila bukti saja tidak ada.
  assertEquals(confirmCalls.length, 0);
});

Deno.test("bukti string kosong -> 422 PROOF_REQUIRED", async () => {
  resetStub();
  resetRpcStub();
  stub.payments.set(PAYMENT_ID, defaultPayment({ proof_storage_path: "" }));
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 422);
  assertEquals(body["code"], "PROOF_REQUIRED");
});

Deno.test("file tidak ditemukan di storage -> 409 PROOF_NOT_FOUND", async () => {
  resetStub();
  resetRpcStub();
  stub.objects = [];
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 409);
  assertEquals(body["code"], "PROOF_NOT_FOUND");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  // Reason datang dari DALAM RPC confirm (verifikasi internal).
  assertEquals(confirmCalls.length, 1);
});

Deno.test("pemilik file salah -> 403 PROOF_OWNER_MISMATCH + log admin", async () => {
  resetStub();
  resetRpcStub();
  stub.objects = [
    { bucket_id: "payment_proofs", name: PROOF_PATH, owner_id: OTHER_CUSTOMER_ID },
  ];
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 403);
  assertEquals(body["code"], "PROOF_OWNER_MISMATCH");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  // Dugaan penipuan dicatat di admin_activity_logs (oleh handler,
  // berdasarkan reason RPC — SATU-SATUNYA insert langsung handler yang
  // tersisa).
  assertEquals(countInserts("admin_activity_logs"), 1);
  const log = stub.inserts[0].row as Record<string, unknown>;
  assertEquals(log["action"], "confirm_manual_payment_rejected");
  const detail = log["detail"] as Record<string, unknown>;
  assertEquals(detail["reason"], "PROOF_OWNER_MISMATCH");
  // RPC mengembalikan HANYA {confirmed, reason} — owner file TIDAK
  // diungkap ke handler, jadi log mencatat proof_owner_id null (bukan
  // owner sebenarnya). Perubahan perilaku yang disengaja (0008 §15).
  assertEquals(detail["proof_owner_id"], null);
  assertEquals(detail["expected_customer_id"], CUSTOMER_ID);
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("file ada di bucket lain -> 422 PROOF_BUCKET_INVALID", async () => {
  resetStub();
  resetRpcStub();
  stub.objects = [
    { bucket_id: "avatars", name: PROOF_PATH, owner_id: CUSTOMER_ID },
  ];
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 422);
  assertEquals(body["code"], "PROOF_BUCKET_INVALID");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
});

Deno.test("path tidak valid -> 422 PROOF_PATH_INVALID", async () => {
  const badPaths = [
    "cust-1/../book-1.jpg", // traversal
    "cust-1/book-1.jpg/extra", // 3 segmen
    "cust-2/book-1.jpg", // segmen pertama bukan customer_id
    "cust-1/book-2.jpg", // segmen kedua bukan booking_id ini
    "cust-1/book-1.exe", // ekstensi tidak diizinkan
    "cust-1/book-1", // tanpa ekstensi
    "cust-1//book-1.jpg", // segmen kosong
    "/book-1.jpg", // segmen pertama kosong
  ];
  for (const bad of badPaths) {
    resetStub();
    resetRpcStub();
    stub.payments.set(PAYMENT_ID, defaultPayment({ proof_storage_path: bad }));
    const { status, body } = await callConfirm(BODY);
    assertEquals(status, 422, bad);
    assertEquals(body["code"], "PROOF_PATH_INVALID", bad);
    assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid", bad);
  }
});

Deno.test("validateProofPath: ekstensi huruf besar diterima (selaras guard !~*)", () => {
  assertEquals(validateProofPath("cust-1/book-1.JPG", CUSTOMER_ID, BOOKING_ID), null);
  assertEquals(validateProofPath("cust-1/book-1.PnG", CUSTOMER_ID, BOOKING_ID), null);
  assertEquals(
    validateProofPath("cust-1/book-1.jpg", CUSTOMER_ID, BOOKING_ID),
    null,
  );
  assert(validateProofPath("cust-1/book-1.gif", CUSTOMER_ID, BOOKING_ID) !== null);
});

Deno.test("bukti dipakai ulang payment lain -> 409 PROOF_ALREADY_USED", async () => {
  resetStub();
  resetRpcStub();
  stub.payments.set(
    PAYMENT_ID_2,
    defaultPayment({ id: PAYMENT_ID_2, proof_storage_path: PROOF_PATH }),
  );
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 409);
  assertEquals(body["code"], "PROOF_ALREADY_USED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
});

Deno.test("nominal tidak cocok -> 422 AMOUNT_MISMATCH", async () => {
  resetStub();
  resetRpcStub();
  stub.bookings.set(BOOKING_ID, defaultBooking({ total_price: AMOUNT + 50000 }));
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 422);
  assertEquals(body["code"], "AMOUNT_MISMATCH");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
});

Deno.test("pembayaran sudah lunas -> 409, tidak ada UPDATE maupun RPC", async () => {
  resetStub();
  resetRpcStub();
  stub.payments.set(PAYMENT_ID, defaultPayment({ status: "paid" }));
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 409);
  assertEquals(body["code"], "PAYMENT_ALREADY_PROCESSED");
  assertEquals(
    stub.requests.filter((r) => r.startsWith("PATCH")).length,
    0,
  );
  // Fail-fast lokal: RPC tidak dipanggil bila status awal sudah paid.
  assertEquals(confirmCalls.length, 0);
});

Deno.test("dua admin mengonfirmasi bersamaan -> tepat satu berhasil, satu 409", async () => {
  resetStub();
  resetRpcStub();
  const [first, second] = await Promise.all([
    callConfirm(BODY),
    callConfirm(BODY),
  ]);
  const statuses = [first.status, second.status].sort();
  assertEquals(statuses, [200, 409]);
  const failed = first.status === 409 ? first : second;
  assertEquals(failed.body["code"], "PAYMENT_ALREADY_PROCESSED");
  // Tepat satu event 'paid' — tidak ada double-confirm.
  assertEquals(countInserts("payment_events"), 1);
  assertEquals(countInserts("admin_activity_logs"), 1);
  assertEquals(countInserts("notifications"), 1);
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "paid");
  // Dua RPC confirm dikirim, tetapi hanya satu yang berhasil (yang
  // kedua melihat status 'paid' di dalam transaksi RPC).
  assertEquals(confirmCalls.length, 2);
  assertEquals(
    stub.requests.filter((r) => r.startsWith("PATCH /rest/v1/payments")).length,
    0,
    "tidak ada PATCH — guard status kini di dalam RPC",
  );
});

Deno.test("kegagalan pencatatan audit di dalam RPC -> 500 CONFIRM_FAILED, ATOMIK (status tetap unpaid)", async () => {
  // A-H1: INSERT jejak gagal SETELAH verifikasi lolos kini membatalkan
  // SELURUH transaksi RPC (dulu: 500 CONFIRM_LOGGED_INCOMPLETE dengan
  // status SUDAH paid). Perilaku baru: tidak ada klaim sukses, status
  // tetap unpaid, TIDAK ADA jejak 'paid' — admin bisa mencoba lagi
  // dengan aman.
  for (
    const table of ["payment_events", "admin_activity_logs", "notifications"] as const
  ) {
    resetStub();
    resetRpcStub();
    stub.failInsert = table;
    const { status, body } = await callConfirm(BODY);
    assertEquals(status, 500, table);
    assertEquals(body["code"], "CONFIRM_FAILED", table);
    // ATOMIK: status TIDAK berubah (dulu 'paid' di sini).
    assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid", table);
    assertEquals(countInserts("payment_events"), 0, table);
    assertEquals(countInserts("admin_activity_logs"), 0, table);
    assertEquals(countInserts("notifications"), 0, table);
    // Pesan ke klien generik — JANGAN bocorkan pesan error mentah stub/DB.
    assert(!(body["error"] as string).includes("STUB"));
  }
});

Deno.test("RPC NOT_ADMIN -> 403 FORBIDDEN, tidak paid", async () => {
  resetStub();
  resetRpcStub();
  setConfirmResultOverride({ confirmed: false, reason: "NOT_ADMIN" });
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 403);
  assertEquals(body["code"], "FORBIDDEN");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("RPC PAYMENT_NOT_FOUND -> 404 (race: payment dihapus setelah pra-validasi)", async () => {
  resetStub();
  resetRpcStub();
  setConfirmResultOverride({ confirmed: false, reason: "PAYMENT_NOT_FOUND" });
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 404);
  assertEquals(body["code"], "PAYMENT_NOT_FOUND");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("RPC PAYMENT_ALREADY_PROCESSED -> 409 (race: status berubah setelah pra-validasi)", async () => {
  resetStub();
  resetRpcStub();
  setConfirmResultOverride({ confirmed: false, reason: "PAYMENT_ALREADY_PROCESSED" });
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 409);
  assertEquals(body["code"], "PAYMENT_ALREADY_PROCESSED");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("RPC reason tak dikenal -> 500 PROOF_VERIFICATION_FAILED fail-closed", async () => {
  resetStub();
  resetRpcStub();
  setConfirmResultOverride({ confirmed: false, reason: "KODE_ASING" });
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 500);
  assertEquals(body["code"], "PROOF_VERIFICATION_FAILED");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("RPC confirmed:true tanpa payment -> 500 CONFIRM_FAILED, bukan 200", async () => {
  resetStub();
  resetRpcStub();
  setConfirmResultOverride({ confirmed: true });
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 500);
  assertEquals(body["code"], "CONFIRM_FAILED");
  // Mock tidak mengubah state (override bypass emulasi) — dan handler
  // tidak mengklaim sukses dengan payload tak lengkap.
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
  assertEquals(countInserts("payment_events"), 0);
});

Deno.test("JWT tidak valid -> 401 UNAUTHENTICATED", async () => {
  resetStub();
  resetRpcStub();
  stub.authUser = null;
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 401);
  assertEquals(body["code"], "UNAUTHENTICATED");
});

Deno.test("bukan admin -> 403 FORBIDDEN", async () => {
  resetStub();
  resetRpcStub();
  stub.profileRole = "customer";
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 403);
  assertEquals(body["code"], "FORBIDDEN");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
});

Deno.test("note lebih dari 500 karakter -> 422 NOTE_TOO_LONG; 500 lolos", async () => {
  resetStub();
  resetRpcStub();
  const long = await callConfirm({ ...BODY, note: "x".repeat(501) });
  assertEquals(long.status, 422);
  assertEquals(long.body["code"], "NOTE_TOO_LONG");

  resetStub();
  resetRpcStub();
  const ok = await callConfirm({ ...BODY, note: "x".repeat(500) });
  assertEquals(ok.status, 200);
});

Deno.test("booking tidak ditemukan -> 404 BOOKING_NOT_FOUND", async () => {
  resetStub();
  resetRpcStub();
  stub.bookings.clear();
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 404);
  assertEquals(body["code"], "BOOKING_NOT_FOUND");
  assertEquals(stub.payments.get(PAYMENT_ID)?.status, "unpaid");
});

Deno.test("payment tidak ditemukan -> 404 PAYMENT_NOT_FOUND", async () => {
  resetStub();
  resetRpcStub();
  stub.payments.clear();
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 404);
  assertEquals(body["code"], "PAYMENT_NOT_FOUND");
});

Deno.test("method bukan transfer manual -> 422", async () => {
  resetStub();
  resetRpcStub();
  stub.payments.set(
    PAYMENT_ID,
    defaultPayment({ method: "qris", gateway: "xendit" }),
  );
  const { status, body } = await callConfirm(BODY);
  assertEquals(status, 422);
  assertEquals(body["code"], "NOT_MANUAL_TRANSFER");
});

Deno.test("method bukan POST -> 405", async () => {
  resetStub();
  resetRpcStub();
  const res = await handleConfirmManualPayment(
    new Request("https://test.supabase.co/functions/v1/confirm-manual-payment", {
      method: "GET",
    }),
  );
  assertEquals(res.status, 405);
});

Deno.test("payment_id kosong -> 400", async () => {
  resetStub();
  resetRpcStub();
  const { status, body } = await callConfirm({});
  assertEquals(status, 400);
  assertEquals(body["code"], "PAYMENT_ID_REQUIRED");
});
