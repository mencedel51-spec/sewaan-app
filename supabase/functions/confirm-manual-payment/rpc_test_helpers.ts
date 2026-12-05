// Helper mock RPC verify_payment_proof + confirm_manual_payment untuk
// Deno.test confirm-manual-payment.
// BUKAN file test (tidak bernama *_test.ts). Dipakai BERSAMA test_helpers.ts:
// installFetchStub() dulu (mock PostgREST + GoTrue), lalu installRpcStub()
// yang MEMBUNGKUS fetch stub itu dan mencegat POST /rest/v1/rpc/
// verify_payment_proof dan /rest/v1/rpc/confirm_manual_payment;
// request lain diteruskan ke stub lama. test_helpers.ts TIDAK diubah
// untuk logika RPC — semua state RPC tinggal di sini.
//
// CARA KERJA MOCK RPC VERIFY (0008 §15):
// computeRpcResult() menghitung hasil RPC dari state stub (payments,
// bookings, objects) dengan URUTAN VALIDASI YANG SAMA seperti SQL 0008 §15:
// payment+booking+customer -> path ada -> format path -> objek ada ->
// bucket -> owner -> anti-pakai-ulang -> amount.
//
// CARA KERJA MOCK RPC CONFIRM (A-H1, § baru 0008):
// computeConfirmResult() meniru SATU transaksi RPC confirm_manual_payment:
// kunci (cek+tulis sinkron) -> PAYMENT_NOT_FOUND / NOT_ADMIN /
// PAYMENT_ALREADY_PROCESSED -> verifikasi internal via computeRpcResult
// (TIDAK diduplikasi) -> UPDATE paid + INSERT payment_events 'paid' +
// admin_activity_logs + notifications, semuanya dalam satu segmen sinkron.
// Handler kini TIDAK LAGI PATCH payments / INSERT jejak sendiri —
// perubahan state stub pada happy path HANYA terjadi lewat emulasi RPC
// ini, persis seperti di produksi. Bila stub.failInsert aktif untuk satu
// tabel jejak, RPC melempar sentinel -> HTTP 500 TANPA perubahan state
// (meniru RAISE yang membatalkan transaksi RPC SQL).
//
// BATAS MOCK (penting): mock ini MENIRUKAN logika RPC di TypeScript —
// ia BUKAN bukti RPC SQL berjalan (itu dibuktikan tes SQL
// supabase/tests/test_rpc_verify_proof.sql dan /tmp/phase1/a-h1-tests.sql
// di Postgres lokal) dan BUKAN bukti RPC berjalan di Cloud (butuh gerbang
// S-D3-cloud + uji confirm end-to-end). Yang dibuktikan di sini: handler
// memanggil SATU RPC service role dengan parameter benar dan memetakan
// setiap reason ke status HTTP yang benar secara fail-closed.
//
// MODE GAGAL (untuk tes fail-closed):
//   setRpcFailMode("http500") -> PostgREST menjawab 500 atas RPC verify.
//   setRpcFailMode("throw")   -> fetch melempar (simulasi timeout/jaringan
//     putus). Keduanya HARUS dijawab handler 500 PROOF_VERIFICATION_FAILED
//     tanpa status berubah.
//   setRpcResultOverride({...}) -> paksa hasil RPC verify tertentu (mis.
//     reason tak dikenal) tanpa mengubah state stub.
//   setConfirmFailMode("http500" | "throw" | "invalid") -> mode gagal
//     RPC confirm: 500 / fetch melempar / respons bukan-objek. Ketiganya
//     HARUS dijawab handler 500 CONFIRM_FAILED tanpa status berubah.
//   setConfirmResultOverride({...}) -> paksa hasil RPC confirm tertentu
//     (tiap reason gagal: NOT_ADMIN, PAYMENT_ALREADY_PROCESSED,
//     PROOF_NOT_FOUND, dsb.) tanpa mengubah state stub.
// resetRpcStub() membersihkan mode/override + riwayat panggilan KEDUA RPC.
import { validateProofPath } from "./index.ts";
import {
  stub,
  SUPABASE_URL,
  ADMIN_ID,
} from "./test_helpers.ts";

export type RpcFailMode = "http500" | "throw" | null;

/** Mode gagal KHUSUS RPC confirm_manual_payment (A-H1): "invalid" =
    RPC mengembalikan respons bukan-objek (JSON string) — handler harus
    500 CONFIRM_FAILED fail-closed. */
export type ConfirmFailMode = "http500" | "throw" | "invalid" | null;

export type RpcParams = {
  p_payment_id: string;
  p_booking_id: string;
  p_customer_id: string;
};

export type RpcResult = { verified: boolean; reason?: string };

export type RpcCall = { apikey: string | null; params: RpcParams };

export type ConfirmParams = {
  p_payment_id: string;
  p_admin_id: string;
};

export type ConfirmResult = {
  confirmed: boolean;
  reason?: string;
  payment?: Record<string, unknown>;
};

export type ConfirmCall = { apikey: string | null; params: ConfirmParams };

/** Riwayat panggilan RPC (untuk assert: dipanggil, parameter, apikey). */
export const rpcCalls: RpcCall[] = [];

/** Riwayat panggilan RPC confirm_manual_payment (A-H1). */
export const confirmCalls: ConfirmCall[] = [];

let rpcFailMode: RpcFailMode = null;
let rpcResultOverride: RpcResult | null = null;

let confirmFailMode: ConfirmFailMode = null;
let confirmResultOverride: ConfirmResult | null = null;

export function setRpcFailMode(mode: RpcFailMode): void {
  rpcFailMode = mode;
}

export function setRpcResultOverride(result: RpcResult | null): void {
  rpcResultOverride = result;
}

export function setConfirmFailMode(mode: ConfirmFailMode): void {
  confirmFailMode = mode;
}

export function setConfirmResultOverride(result: ConfirmResult | null): void {
  confirmResultOverride = result;
}

export function resetRpcStub(): void {
  rpcFailMode = null;
  rpcResultOverride = null;
  rpcCalls.length = 0;
  confirmFailMode = null;
  confirmResultOverride = null;
  confirmCalls.length = 0;
}

function jsonRes(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

/**
 * Tiruan logika SQL public.verify_payment_proof (0008 §15) atas state stub.
 * Urutan dan reason code SAMA dengan SQL — bila SQL berubah, ubah juga ini
 * (dan sebaliknya); divergensi keduanya adalah bug mock, bukan bug handler.
 */
export function computeRpcResult(params: RpcParams): RpcResult {
  const payment = stub.payments.get(params.p_payment_id);
  const booking = payment ? stub.bookings.get(payment.booking_id) : undefined;
  // (1) Payment ada + milik booking yang dimaksud + booking milik customer.
  if (
    !payment || !booking ||
    payment.booking_id !== params.p_booking_id ||
    booking.customer_id !== params.p_customer_id
  ) {
    return { verified: false, reason: "BOOKING_MISMATCH" };
  }
  // (2) Bukti wajib ada.
  const path = payment.proof_storage_path;
  if (!path || path.trim() === "") {
    return { verified: false, reason: "PROOF_NOT_FOUND" };
  }
  // (3) Format path (validasi yang sama seperti handler + guard D3).
  if (validateProofPath(path, booking.customer_id, payment.booking_id) !== null) {
    return { verified: false, reason: "PROOF_PATH_INVALID" };
  }
  // (4) Objek ada; bila nama sama ada di dua bucket, utamakan payment_proofs
  //     (sama seperti ORDER BY di SQL).
  const objs = stub.objects.filter((o) => o.name === path);
  if (objs.length === 0) {
    return { verified: false, reason: "PROOF_NOT_FOUND" };
  }
  const obj = objs.find((o) => o.bucket_id === "payment_proofs") ?? objs[0];
  if (obj.bucket_id !== "payment_proofs") {
    return { verified: false, reason: "PROOF_BUCKET_INVALID" };
  }
  // (5) Pemilik file = customer pemesan (owner_id teks).
  if (obj.owner_id !== booking.customer_id) {
    return { verified: false, reason: "PROOF_OWNER_MISMATCH" };
  }
  // (6) Anti-pakai-ulang.
  const reused = [...stub.payments.values()].some(
    (p) => p.id !== payment.id && p.proof_storage_path === path,
  );
  if (reused) {
    return { verified: false, reason: "PROOF_ALREADY_USED" };
  }
  // (7) Nominal = total booking.
  if (payment.amount !== booking.total_price) {
    return { verified: false, reason: "AMOUNT_MISMATCH" };
  }
  return { verified: true };
}

/**
 * Tiruan logika SQL public.confirm_manual_payment (A-H1, § baru 0008)
 * atas state stub. Urutan dan reason code SAMA dengan SQL — bila SQL
 * berubah, ubah juga ini (dan sebaliknya).
 *
 *   (0) p_admin_id NULL -> NOT_ADMIN; (b) payment tidak ada ->
 *   PAYMENT_NOT_FOUND; (c) p_admin_id bukan admin di stub (harus
 *   ADMIN_ID dan stub.profileRole === "admin") -> NOT_ADMIN;
 *   (d) status bukan unpaid/pending -> PAYMENT_ALREADY_PROCESSED;
 *   (e) verifikasi internal lewat computeRpcResult (logika §15, TIDAK
 *   diduplikasi) -> reason verify apa adanya; (f)+(g) UPDATE paid +
 *   INSERT payment_events 'paid' + admin_activity_logs + notifications
 *   dalam SATU segmen sinkron tanpa await di antaranya (cek ulang
 *   status + tulis + catat) — inilah yang membuat cek+tulis atomik di
 *   mock ini (meniru satu transaksi RPC di Postgres).
 *
 * ATOMISITAS INSERT: bila stub.failInsert aktif untuk salah satu dari
 * ketiga tabel jejak, fungsi ini MELEMPAR Error sentinel
 * STUB_CONFIRM_INSERT_FAILED SEBELUM mengubah state apa pun — meniru
 * RAISE di dalam RPC SQL yang membatalkan seluruh transaksi (status
 * tetap unpaid, TIDAK ADA jejak 'paid'). Rute HTTP menangkap sentinel
 * itu dan menjawab 500. Jangan panggil fungsi ini langsung dengan
 * failInsert aktif kecuali untuk menguji lemparan itu.
 */
export function computeConfirmResult(params: ConfirmParams): ConfirmResult {
  const payment = stub.payments.get(params.p_payment_id);
  // (b) Payment tidak ada.
  if (!payment) {
    return { confirmed: false, reason: "PAYMENT_NOT_FOUND" };
  }
  // (0)+(c) Admin wajib + harus admin. Stub hanya mengenal ADMIN_ID;
  // profil non-admin (atau tanpa profil) -> NOT_ADMIN.
  if (
    !params.p_admin_id || params.p_admin_id !== ADMIN_ID ||
    stub.profileRole !== "admin"
  ) {
    return { confirmed: false, reason: "NOT_ADMIN" };
  }
  // (d) Status harus unpaid/pending.
  if (payment.status !== "unpaid" && payment.status !== "pending") {
    return { confirmed: false, reason: "PAYMENT_ALREADY_PROCESSED" };
  }
  // (e) Verifikasi bukti internal (logika §15 via computeRpcResult).
  //     Booking harus ada agar customer diketahui; bila tidak ada,
  //     handler sudah 404 BOOKING_NOT_FOUND lebih dulu — di sini
  //     BOOKING_MISMATCH adalah pengaman lapis kedua.
  const booking = stub.bookings.get(payment.booking_id);
  if (!booking) {
    return { confirmed: false, reason: "BOOKING_MISMATCH" };
  }
  const v = computeRpcResult({
    p_payment_id: payment.id,
    p_booking_id: payment.booking_id,
    p_customer_id: booking.customer_id,
  });
  if (!v.verified) {
    return { confirmed: false, reason: v.reason };
  }
  // (f)+(g) — SATU segmen sinkron: cek ulang status, tulis, catat.
  //     Bila satu INSERT jejak gagal (failInsert), SELURUH RPC gagal
  //     atomik: lempar SEBELUM state berubah (lihat docblock di atas).
  if (
    stub.failInsert === "payment_events" ||
    stub.failInsert === "admin_activity_logs" ||
    stub.failInsert === "notifications"
  ) {
    throw new Error(
      "STUB_CONFIRM_INSERT_FAILED: insert " + stub.failInsert + " gagal (stub)",
    );
  }
  const fresh = stub.payments.get(payment.id);
  if (!fresh || (fresh.status !== "unpaid" && fresh.status !== "pending")) {
    return { confirmed: false, reason: "PAYMENT_ALREADY_PROCESSED" };
  }
  const updated = {
    ...fresh,
    status: "paid",
    paid_at: new Date().toISOString(),
    confirmed_by: params.p_admin_id,
  };
  stub.payments.set(fresh.id, updated);
  const proofAudit = {
    proof_verified: true,
    proof_bucket: "payment_proofs",
    proof_owner_id: booking.customer_id,
  };
  stub.inserts.push({
    table: "payment_events",
    row: {
      payment_id: payment.id,
      event_type: "paid",
      gateway_status: "manual_transfer_confirmed_by_admin",
      raw_payload: {
        confirmed_by: params.p_admin_id,
        proof_storage_path: payment.proof_storage_path,
        ...proofAudit,
      },
    },
  });
  stub.inserts.push({
    table: "admin_activity_logs",
    row: {
      admin_id: params.p_admin_id,
      action: "confirm_manual_payment",
      target_type: "payment",
      target_id: payment.id,
      detail: { amount: payment.amount, ...proofAudit },
    },
  });
  stub.inserts.push({
    table: "notifications",
    row: {
      user_id: booking.customer_id,
      booking_id: payment.booking_id,
      title: "Transfer diterima",
      body: `Transfer bank untuk pesanan ${booking.booking_code} sudah dikonfirmasi admin.`,
      type: "payment",
    },
  });
  return { confirmed: true, payment: updated };
}

/**
 * Bungkus globalThis.fetch (yang sudah dipasang installFetchStub) dengan
 * pencegat RPC. HARUS dipanggil SETELAH installFetchStub().
 */
export function installRpcStub(): void {
  const prevFetch = globalThis.fetch;
  globalThis.fetch = (async (
    input: string | URL | Request,
    init?: RequestInit,
  ) => {
    const req = input instanceof Request ? input : new Request(input, init);
    const url = new URL(req.url);
    const method = (init?.method ?? req.method ?? "GET").toUpperCase();
    if (
      url.pathname === "/rest/v1/rpc/verify_payment_proof" &&
      method === "POST"
    ) {
      stub.requests.push(`${method} ${url.pathname}${url.search}`);
      const params = JSON.parse(await req.text()) as RpcParams;
      rpcCalls.push({ apikey: req.headers.get("apikey"), params });
      if (rpcFailMode === "throw") {
        throw new Error("RPC timeout (stub)");
      }
      if (rpcFailMode === "http500") {
        return jsonRes(
          { message: "RPC gagal (stub)", code: "STUB_RPC_FAILED" },
          500,
        );
      }
      if (rpcResultOverride) {
        return jsonRes(rpcResultOverride);
      }
      return jsonRes(computeRpcResult(params));
    }
    // --- RPC confirm_manual_payment (A-H1): SATU-SATUNYA RPC yang
    //     dipanggil handler kini. Emulasi setia dari state stub
    //     (computeConfirmResult): kunci + validasi + verifikasi
    //     internal + UPDATE + jejak, atomik. ---
    if (
      url.pathname === "/rest/v1/rpc/confirm_manual_payment" &&
      method === "POST"
    ) {
      stub.requests.push(`${method} ${url.pathname}${url.search}`);
      const params = JSON.parse(await req.text()) as ConfirmParams;
      confirmCalls.push({ apikey: req.headers.get("apikey"), params });
      if (confirmFailMode === "throw") {
        throw new Error("RPC timeout (stub)");
      }
      if (confirmFailMode === "http500") {
        return jsonRes(
          { message: "RPC gagal (stub)", code: "STUB_RPC_FAILED" },
          500,
        );
      }
      if (confirmFailMode === "invalid") {
        // Respons bukan-objek: handler harus 500 CONFIRM_FAILED.
        return jsonRes("bukan-objek");
      }
      if (confirmResultOverride) {
        return jsonRes(confirmResultOverride);
      }
      try {
        return jsonRes(computeConfirmResult(params));
      } catch (e) {
        // Sentinel STUB_CONFIRM_INSERT_FAILED: INSERT jejak gagal di
        // dalam RPC -> seluruh transaksi batal (PostgREST 500).
        if (
          e instanceof Error &&
          e.message.startsWith("STUB_CONFIRM_INSERT_FAILED")
        ) {
          return jsonRes(
            { message: "RPC gagal (stub): insert audit gagal", code: "STUB_RPC_FAILED" },
            500,
          );
        }
        throw e;
      }
    }
    return prevFetch(input, init);
  }) as typeof fetch;
}

/** Kunci service role palsu yang dipakai setupEnv() (untuk assert). */
export const FAKE_SERVICE_ROLE_KEY = "TEST_ONLY_FAKE_SERVICE_ROLE_KEY";
export const FAKE_ANON_KEY = "TEST_ONLY_FAKE_ANON_KEY";
export { SUPABASE_URL };
