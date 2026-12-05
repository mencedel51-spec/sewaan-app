// SEWAAN — Edge Function: confirm-manual-payment
// Admin mengonfirmasi pembayaran TRANSFER BANK MANUAL.
// *** BUKAN pembayaran gateway: tidak ada webhook, tidak ada Xendit. ***
//
// Alur transfer manual (migrasi 0006):
//  1. Pelanggan pilih "Transfer Bank" -> payments (bank_transfer, manual).
//  2. Pelanggan transfer ke rekening di platform_settings, lalu menandai
//     "Saya sudah transfer" + WAJIB unggah bukti (bucket payment_proofs).
//  3. ADMIN memeriksa mutasi rekening + bukti, lalu memanggil function ini.
//     HANYA function ini yang boleh mengubah status manual jadi 'paid'.
//  4. Dicatat: payment_events 'paid' + admin_activity_logs.
//
// KONFIRMASI ATOMIK (A-H1, FASE 1) — verifikasi + UPDATE + jejak audit
//  kini SATU RPC public.confirm_manual_payment (0008, § baru setelah
//  §15 verify_payment_proof; SECURITY DEFINER, hanya service_role).
//  RPC itu, DALAM SATU transaksi Postgres: mengunci baris payment
//  (SELECT ... FOR UPDATE), memvalidasi admin, memverifikasi bukti lewat
//  verify_payment_proof (§15, dipanggil internal), UPDATE paid, lalu
//  INSERT payment_events 'paid' + admin_activity_logs + notifications.
//  Handler TIDAK LAGI memanggil verify_payment_proof sendiri, TIDAK
//  LAGI UPDATE payments, dan TIDAK LAGI INSERT jejak apa pun — jadi
//  TIDAK ADA lagi jendela TOCTOU antara verifikasi dan UPDATE, dan
//  TIDAK ADA lagi keadaan "sudah paid tapi jejak tidak lengkap"
//  (CONFIRM_LOGGED_INCOMPLETE sudah pensiun: kegagalan di dalam RPC
//  membatalkan seluruh transaksi).
//  Validasi awal handler (admin JWT, payment ada, method manual, status
//  awal, booking ada, bukti wajib, format path) TETAP dipertahankan
//  sebagai fail-fast SEBELUM memanggil RPC — RPC memvalidasi ulang
//  semuanya dari baris yang dikunci (defense-in-depth).
//  Reason RPC -> status: PAYMENT_NOT_FOUND -> 404; NOT_ADMIN -> 403;
//  PAYMENT_ALREADY_PROCESSED -> 409; PROOF_NOT_FOUND -> 409 (minta
//  pelanggan unggah ulang); PROOF_BUCKET_INVALID -> 422;
//  PROOF_PATH_INVALID -> 422; PROOF_OWNER_MISMATCH -> 403 +
//  admin_activity_logs (dugaan penipuan; owner file TIDAK diungkap RPC,
//  jadi log mencatat null); PROOF_ALREADY_USED -> 409;
//  AMOUNT_MISMATCH -> 422; BOOKING_MISMATCH -> 409.
//  RPC error/timeout/respons kosong/malformed -> 500 CONFIRM_FAILED
//  (kegagalan pemanggilan RPC itu sendiri, bukan alasan verifikasi);
//  reason tak dikenal -> 500 PROOF_VERIFICATION_FAILED (kontrak lama
//  dipertahankan untuk alasan verifikasi). Keduanya fail-closed: JANGAN
//  lanjut, JANGAN klaim sukses.
//  Sukses: 200 + {payment: <baris payments sesudah UPDATE dari RPC>,
//  confirmed_by: admin.id} — bentuk respons sama seperti sebelumnya.
//  CATATAN: `note` admin tetap divalidasi panjangnya, tetapi TIDAK lagi
//  tersimpan di jejak audit karena tanda tangan RPC (p_payment_id,
//  p_admin_id) tidak membawa note (lihat a-h1-notes.md).
// Status TIDAK PERNAH jadi 'paid' bila satu validasi di atas gagal.
// Auth: getAuthedUser gagal -> 401, requireRole gagal -> 403 (bukan 500).
// Pesan error ke client generik; detail internal hanya ke console.error.
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { json, error, handleOptions, readBody } from "../_shared/http.ts";
import {
  serviceClient,
  getAuthedUser,
  requireRole,
  type AuthedUser,
} from "../_shared/supabase.ts";

// ============================================================
// Konfigurasi
// ============================================================
/** Ekstensi bukti yang diizinkan (sama seperti guard D3, 0008). */
const PROOF_EXTENSIONS = ["jpg", "jpeg", "png", "webp"];
/** Panjang maksimum catatan admin. */
const MAX_NOTE_LENGTH = 500;

// ============================================================
// Helper
// ============================================================

/** Escape string agar aman dipakai di dalam RegExp. */
function escapeRegExp(s: string): string {
  return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
}

/**
 * Validasi format path bukti: tepat 2 segmen
 * `<customer_id>/<booking_id>.<ext>`, tolak '..', tolak segmen kosong,
 * ekstensi di allowlist (case-insensitive, selaras guard D3 `!~*`).
 * Mengembalikan null bila valid, atau alasan singkat bila tidak valid
 * (alasan TIDAK berisi nilai path — jangan bocorkan path ke client).
 */
export function validateProofPath(
  path: string,
  customerId: string,
  bookingId: string,
): string | null {
  if (path.includes("..")) return "path mengandung traversal";
  const segments = path.split("/");
  if (segments.length !== 2) return "path harus tepat 2 segmen";
  const [first, second] = segments;
  if (!first || !second) return "segmen path tidak boleh kosong";
  if (first !== customerId) return "segmen pertama bukan customer_id";
  const re = new RegExp(
    `^${escapeRegExp(bookingId)}\\.(?:${PROOF_EXTENSIONS.join("|")})$`,
    "i",
  );
  if (!re.test(second)) return "segmen kedua bukan <booking_id>.<ext>";
  return null;
}

/**
 * Tulis log admin untuk penolakan konfirmasi karena pemilik file tidak
 * cocok (dugaan penipuan). RPC verify_payment_proof TIDAK mengembalikan
 * owner file (return minimal {verified, reason}), jadi proofOwnerId di
 * sini null — yang dicatat adalah payment + customer yang diharapkan.
 * Bila INSERT log gagal, kegagalan dicatat ke console.error secara
 * TERSTRUKTUR (JSON, bukan hilang diam-diam); penolakan sendiri tetap
 * 403 fail-closed (tidak ada status yang berubah), yang hilang hanya
 * jejak auditnya — dan itu kini terlihat di log server.
 */
async function logOwnerMismatch(
  svc: ReturnType<typeof serviceClient>,
  adminId: string,
  paymentId: string,
  proofPath: string,
  proofOwnerId: string | null,
  expectedCustomerId: string,
): Promise<void> {
  const { error: logErr } = await svc.from("admin_activity_logs").insert({
    admin_id: adminId,
    action: "confirm_manual_payment_rejected",
    target_type: "payment",
    target_id: paymentId,
    detail: {
      reason: "PROOF_OWNER_MISMATCH",
      proof_storage_path: proofPath,
      proof_owner_id: proofOwnerId,
      expected_customer_id: expectedCustomerId,
    },
  });
  if (logErr) {
    console.error(
      "[confirm-manual-payment] GAGAL mencatat admin_activity_logs " +
        "PROOF_OWNER_MISMATCH: " +
        JSON.stringify({
          payment_id: paymentId,
          expected_customer_id: expectedCustomerId,
          proof_owner_id: proofOwnerId,
          error: logErr.message,
        }),
    );
  }
}

// ============================================================
// Handler (diekspos untuk Deno.test; serve() di bawah)
// ============================================================
export async function handleConfirmManualPayment(
  req: Request,
): Promise<Response> {
  const opt = handleOptions(req);
  if (opt) return opt;

  try {
    if (req.method !== "POST") {
      return error("Hanya POST", 405, "METHOD_NOT_ALLOWED");
    }

    // --- Auth: JWT tidak valid -> 401; bukan admin -> 403 (bukan 500).
    //     Pengecualian: secret env belum diatur adalah misconfig server.
    let admin: AuthedUser;
    try {
      admin = await getAuthedUser(req);
    } catch (e) {
      const msg = e instanceof Error ? e.message : "";
      if (msg.includes("belum diatur")) {
        console.error("[confirm-manual-payment] secret belum diatur:", msg);
        return error("Kesalahan konfigurasi server", 500, "SERVER_MISCONFIGURED");
      }
      return error("Tidak terautentikasi", 401, "UNAUTHENTICATED");
    }
    try {
      requireRole(admin, ["admin"]);
    } catch {
      return error("Peran tidak diizinkan untuk aksi ini", 403, "FORBIDDEN");
    }

    let body: { payment_id: string; note?: string };
    try {
      body = await readBody<{ payment_id: string; note?: string }>(req);
    } catch {
      return error("Body harus JSON yang valid", 400, "INVALID_JSON");
    }
    if (!body.payment_id) {
      return error("payment_id wajib diisi", 400, "PAYMENT_ID_REQUIRED");
    }
    if (body.note !== undefined && body.note.length > MAX_NOTE_LENGTH) {
      return error(
        `note maksimal ${MAX_NOTE_LENGTH} karakter`,
        422,
        "NOTE_TOO_LONG",
      );
    }
    // note tetap divalidasi panjangnya di atas, tetapi TIDAK lagi
    // diteruskan ke mana pun: tanda tangan RPC confirm_manual_payment
    // (p_payment_id, p_admin_id) tidak membawa note, jadi note tidak
    // lagi tersimpan di jejak audit (lihat catatan di header file).

    const svc = serviceClient();
    const { data: payment, error: pErr } = await svc
      .from("payments")
      .select("id, booking_id, method, gateway, status, amount, proof_storage_path")
      .eq("id", body.payment_id)
      .single();
    if (pErr || !payment) {
      return error("Payment tidak ditemukan", 404, "PAYMENT_NOT_FOUND");
    }
    if (payment.method !== "bank_transfer" || payment.gateway !== "manual") {
      return error(
        "Function ini hanya untuk transfer bank MANUAL (bukan gateway)",
        422,
        "NOT_MANUAL_TRANSFER",
      );
    }
    if (!["unpaid", "pending"].includes(payment.status)) {
      return error(
        `Payment sudah berstatus ${payment.status}`,
        409,
        "PAYMENT_ALREADY_PROCESSED",
      );
    }

    // --- (1) Muat booking pemilik pembayaran. ---
    const { data: booking, error: bErr } = await svc
      .from("bookings")
      .select("customer_id, total_price, booking_code")
      .eq("id", payment.booking_id)
      .single();
    if (bErr || !booking) {
      return error("Booking tidak ditemukan", 404, "BOOKING_NOT_FOUND");
    }

    // --- (2) Bukti transfer WAJIB untuk konfirmasi. ---
    const proofPath: string | null = payment.proof_storage_path ?? null;
    if (!proofPath) {
      return error(
        "Bukti transfer wajib diunggah sebelum konfirmasi",
        422,
        "PROOF_REQUIRED",
      );
    }

    // --- (3) Validasi format path server-side. ---
    const pathProblem = validateProofPath(
      proofPath,
      booking.customer_id,
      payment.booking_id,
    );
    if (pathProblem) {
      console.error(
        "[confirm-manual-payment] PROOF_PATH_INVALID:",
        pathProblem,
      );
      return error("Path bukti transfer tidak valid", 422, "PROOF_PATH_INVALID");
    }

    // --- (4) Konfirmasi atomik lewat SATU RPC confirm_manual_payment
    //         (A-H1). RPC (SECURITY DEFINER, service_role saja) dalam
    //         SATU transaksi Postgres: kunci baris payment, validasi
    //         admin, verifikasi bukti lewat verify_payment_proof (§15),
    //         UPDATE paid, INSERT payment_events 'paid' +
    //         admin_activity_logs + notifications. Handler TIDAK LAGI
    //         memanggil verify_payment_proof sendiri, TIDAK LAGI UPDATE
    //         payments, dan TIDAK LAGI INSERT jejak — tidak ada jendela
    //         TOCTOU antara verifikasi dan UPDATE.
    //         RPC error/timeout/respons kosong/malformed ->
    //         500 CONFIRM_FAILED, fail-closed. Reason tak dikenal ->
    //         500 PROOF_VERIFICATION_FAILED, fail-closed. ---
    const { data: rpcData, error: rpcErr } = await svc.rpc(
      "confirm_manual_payment",
      {
        p_payment_id: payment.id,
        p_admin_id: admin.id,
      },
    );
    if (rpcErr || !rpcData || typeof rpcData !== "object") {
      console.error(
        "[confirm-manual-payment] RPC confirm_manual_payment gagal:",
        rpcErr?.message ?? "respons RPC kosong/tidak dikenal",
      );
      return error(
        "Gagal mengonfirmasi pembayaran",
        500,
        "CONFIRM_FAILED",
      );
    }
    const rpc = rpcData as {
      confirmed?: unknown;
      reason?: unknown;
      payment?: unknown;
    };
    if (rpc.confirmed !== true) {
      const reason = typeof rpc.reason === "string" ? rpc.reason : "";
      switch (reason) {
        case "PAYMENT_NOT_FOUND":
          return error("Payment tidak ditemukan", 404, "PAYMENT_NOT_FOUND");
        case "NOT_ADMIN":
          // Handler sudah memeriksa requireRole(admin) di atas; reason
          // ini hanya terjangkau bila peran admin berubah/dihapus di
          // antara pemeriksaan awal dan RPC (race) — tetap 403.
          return error(
            "Peran tidak diizinkan untuk aksi ini",
            403,
            "FORBIDDEN",
          );
        case "PAYMENT_ALREADY_PROCESSED":
          return error(
            "Payment sudah dikonfirmasi atau berubah status",
            409,
            "PAYMENT_ALREADY_PROCESSED",
          );
        case "PROOF_NOT_FOUND":
          return error(
            "Bukti transfer tidak ditemukan, minta pelanggan unggah ulang",
            409,
            "PROOF_NOT_FOUND",
          );
        case "PROOF_OWNER_MISMATCH":
          // RPC TIDAK mengembalikan owner file (return minimal), jadi
          // log mencatat proof_owner_id null — lihat logOwnerMismatch.
          await logOwnerMismatch(
            svc,
            admin.id,
            payment.id,
            proofPath,
            null,
            booking.customer_id,
          );
          return error(
            "Pemilik file bukti tidak cocok dengan pemilik pesanan",
            403,
            "PROOF_OWNER_MISMATCH",
          );
        case "PROOF_ALREADY_USED":
          return error(
            "Bukti transfer sudah dipakai pembayaran lain",
            409,
            "PROOF_ALREADY_USED",
          );
        case "AMOUNT_MISMATCH":
          return error(
            "Nominal pembayaran tidak cocok dengan total pesanan",
            422,
            "AMOUNT_MISMATCH",
          );
        case "PROOF_PATH_INVALID":
          return error(
            "Path bukti transfer tidak valid",
            422,
            "PROOF_PATH_INVALID",
          );
        case "PROOF_BUCKET_INVALID":
          return error(
            "Bukti transfer tidak berada di bucket payment_proofs",
            422,
            "PROOF_BUCKET_INVALID",
          );
        case "BOOKING_MISMATCH":
          console.error(
            "[confirm-manual-payment] BOOKING_MISMATCH dari RPC " +
              "confirm_manual_payment untuk payment " + payment.id,
          );
          return error(
            "Pembayaran tidak cocok dengan pesanan",
            409,
            "BOOKING_MISMATCH",
          );
        default:
          console.error(
            "[confirm-manual-payment] reason RPC tak dikenal:",
            reason,
          );
          return error(
            "Bukti transfer tidak dapat diverifikasi saat ini",
            500,
            "PROOF_VERIFICATION_FAILED",
          );
      }
    }

    // --- (5) Sukses: RPC mengembalikan baris payments sesudah UPDATE.
    //         Bila kontrak itu dilanggar (confirmed:true tanpa payment),
    //         jawab 500 CONFIRM_FAILED — JANGAN klaim sukses dengan
    //         payload yang tidak lengkap. (Pembayaran SUDAH paid di DB
    //         pada titik ini; percobaan ulang admin akan dijawab RPC
    //         409 PAYMENT_ALREADY_PROCESSED, jadi tidak ada double-confirm.)
    const confirmedPayment = rpc.payment;
    if (
      !confirmedPayment || typeof confirmedPayment !== "object" ||
      (confirmedPayment as Record<string, unknown>)["status"] !== "paid"
    ) {
      console.error(
        "[confirm-manual-payment] RPC confirmed:true tanpa baris " +
          "payment yang valid untuk payment " + payment.id,
      );
      return error(
        "Gagal mengonfirmasi pembayaran",
        500,
        "CONFIRM_FAILED",
      );
    }

    return json({ payment: confirmedPayment, confirmed_by: admin.id });
  } catch (e) {
    // Pesan generik ke client; detail hanya ke log server.
    console.error(
      "[confirm-manual-payment] error:",
      e instanceof Error ? e.message : "unknown",
    );
    return error("Kesalahan server", 500, "INTERNAL_ERROR");
  }
}

if (import.meta.main) {
  serve(handleConfirmManualPayment);
}
