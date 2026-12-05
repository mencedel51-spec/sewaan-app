// ============================================================================
// DRAFT — menunggu keputusan kebijakan konfirmasi tunai Riki; belum dipakai;
// JANGAN dihubungkan ke transition_booking atau rute apa pun.
// ============================================================================
// SEWAAN — Edge Function: confirm-cash-payment (DRAFT NON-AKTIF, 6 Des 2026)
//
// STATUS: DRAFT. File ini BELUM dipakai di mana pun: TIDAK didaftarkan di
// supabase/config.toml (config.toml bahkan tidak punya blok [functions.*]),
// TIDAK dipanggil transition_booking, TIDAK dipanggil aplikasi, dan TIDAK
// ADA TES yang mengklaimnya sebagai jalur produksi. File ini hanya
// menunjukkan BENTUK handler yang akan dipakai BILA Riki memutuskan
// kebijakan konfirmasi pembayaran tunai (temuan E-H1). Sebelum keputusan
// itu ada, payment tunai TIDAK PUNYA jalur menjadi 'paid' — dan itulah
// sebabnya setting require_paid_before_completed=true akan memblokir
// semua booking tunai (lihat /tmp/phase1/e-h1-setting.sql).
//
// ALUR YANG DIUSULKAN (menunggu keputusan Riki):
//  1. Pelanggan pilih "Tunai" -> payments (cash, gateway null, 'unpaid')
//     via RLS payments_insert_cash (0002).
//  2. Mitra menerima uang tunai di lokasi (atau admin menerima laporan),
//     lalu pemanggil function ini: ADMIN, atau MITRA PEMILIK booking.
//  3. Function memverifikasi: payment memang tunai (method='cash',
//     gateway null), status masih 'unpaid'/'pending', lalu UPDATE atomik
//     menjadi 'paid' + paid_at + confirmed_by (satu statement, guard
//     status di WHERE — pola yang sama dengan confirm-manual-payment).
//  4. Dicatat: payment_events 'paid' + (bila admin) admin_activity_logs
//     + notifikasi ke pelanggan.
//  5. TIDAK ADA verifikasi file bukti: tunai tidak punya bukti upload.
//     Kepercayaan bertumpu pada SIAPA yang mengonfirmasi (admin / mitra
//     pemilik) — dan justru itulah yang harus diputuskan Riki.
//
// YANG MASIH BERUPA PERTANYAAN KEBIJAKAN (JANGAN anggap terjawab):
//  Q-a. Siapa yang BOLEH mengonfirmasi tunai: admin saja, atau mitra
//       pemilik juga? Draft ini mengizinkan keduanya (mitra hanya untuk
//       booking miliknya sendiri) — pilihan ini BELUM disetujui.
//  Q-b. Apakah konfirmasi mitra butuh persetujuan/pengecekan admin
//       (mis. admin memverifikasi laporan mitra)? Draft ini TIDAK punya
//       langkah itu.
//  Q-c. Apakah satu booking boleh punya lebih dari satu payment tunai,
//       dan payment mana yang dikonfirmasi bila ada duplikat? Draft ini
//       mengonfirmasi SATU payment_id yang diminta, tanpa memeriksa
//       payment lain untuk booking yang sama.
//  Q-d. Apakah konfirmasi tunai boleh dilakukan SEBELUM pekerjaan selesai
//       (bayar di muka di lokasi) atau HANYA setelahnya? Draft ini tidak
//       memeriksa status booking sama sekali.
//  Sampai Riki menjawab, JANGAN aktifkan function ini.
//
// Auth: getAuthedUser gagal -> 401, requireRole gagal -> 403 (bukan 500),
// mengikuti confirm-manual-payment.
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { json, error, handleOptions, readBody } from "../_shared/http.ts";
import {
  serviceClient,
  getAuthedUser,
  requireRole,
  type AuthedUser,
} from "../_shared/supabase.ts";

/** Panjang maksimum catatan konfirmasi. */
const MAX_NOTE_LENGTH = 500;

// ============================================================
// Handler (diekspos untuk Deno.test kelak — BUKAN dipakai produksi)
// ============================================================
export async function handleConfirmCashPayment(
  req: Request,
): Promise<Response> {
  const opt = handleOptions(req);
  if (opt) return opt;

  try {
    if (req.method !== "POST") {
      return error("Hanya POST", 405, "METHOD_NOT_ALLOWED");
    }

    // --- Auth: JWT tidak valid -> 401; bukan admin/mitra -> 403.
    let caller: AuthedUser;
    try {
      caller = await getAuthedUser(req);
    } catch (e) {
      const msg = e instanceof Error ? e.message : "";
      if (msg.includes("belum diatur")) {
        console.error("[confirm-cash-payment] secret belum diatur:", msg);
        return error("Kesalahan konfigurasi server", 500, "SERVER_MISCONFIGURED");
      }
      return error("Tidak terautentikasi", 401, "UNAUTHENTICATED");
    }
    try {
      // DRAFT: peran yang diizinkan (admin + mitra) BELUM diputuskan Riki.
      requireRole(caller, ["admin", "partner"]);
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
    const note = body.note ?? null;
    const isAdmin = caller.role === "admin";

    const svc = serviceClient();
    const { data: payment, error: pErr } = await svc
      .from("payments")
      .select("id, booking_id, method, gateway, status, amount")
      .eq("id", body.payment_id)
      .single();
    if (pErr || !payment) {
      return error("Payment tidak ditemukan", 404, "PAYMENT_NOT_FOUND");
    }

    // --- Muat booking pemilik pembayaran (untuk kepemilikan mitra). ---
    const { data: booking, error: bErr } = await svc
      .from("bookings")
      .select("customer_id, partner_id, total_price, booking_code")
      .eq("id", payment.booking_id)
      .single();
    if (bErr || !booking) {
      return error("Booking tidak ditemukan", 404, "BOOKING_NOT_FOUND");
    }

    // --- Mitra hanya boleh mengonfirmasi booking miliknya sendiri. ---
    // Admin boleh untuk booking mana pun. (DRAFT: aturan ini belum
    // diputuskan Riki — lihat Q-a di header.)
    if (!isAdmin) {
      const { data: profile } = await svc
        .from("partner_profiles")
        .select("user_id")
        .eq("id", booking.partner_id)
        .single();
      if (!profile || profile.user_id !== caller.id) {
        return error(
          "Mitra hanya boleh mengonfirmasi pembayaran booking miliknya",
          403,
          "NOT_BOOKING_OWNER",
        );
      }
    }

    // --- Hanya payment TUNAI (method='cash', gateway null — sesuai RLS
    //     payments_insert_cash di 0002). Bukan transfer/gateway. ---
    if (payment.method !== "cash" || payment.gateway !== null) {
      return error(
        "Function ini hanya untuk pembayaran TUNAI (bukan transfer/gateway)",
        422,
        "NOT_CASH_PAYMENT",
      );
    }
    if (!["unpaid", "pending"].includes(payment.status)) {
      return error(
        `Payment sudah berstatus ${payment.status}`,
        409,
        "PAYMENT_ALREADY_PROCESSED",
      );
    }

    // --- TIDAK ADA verifikasi bukti: tunai tidak punya bukti upload.
    //     (Sengaja: ini bedanya dengan confirm-manual-payment yang
    //     WAJIB memverifikasi bukti transfer lewat RPC.) ---

    // --- UPDATE atomik: satu statement, guard status di WHERE.
    //     0 baris -> pemanggil lain sudah mengonfirmasi lebih dulu. ---
    const confirmedBy = isAdmin ? "admin" : "partner";
    const { data: updated, error: uErr } = await svc
      .from("payments")
      .update({
        status: "paid",
        paid_at: new Date().toISOString(),
        confirmed_by: caller.id,
      })
      .eq("id", payment.id)
      .in("status", ["unpaid", "pending"])
      .select()
      .single();
    if (uErr) {
      // PGRST116 = .single() atas 0 baris: guard status tidak cocok lagi.
      if (uErr.code === "PGRST116") {
        return error(
          "Payment sudah dikonfirmasi atau berubah status",
          409,
          "PAYMENT_ALREADY_CONFIRMED",
        );
      }
      console.error("[confirm-cash-payment] UPDATE gagal:", uErr.message);
      return error("Gagal mengonfirmasi pembayaran", 500, "CONFIRM_FAILED");
    }
    if (!updated) {
      return error(
        "Payment sudah dikonfirmasi atau berubah status",
        409,
        "PAYMENT_ALREADY_CONFIRMED",
      );
    }

    // --- Jejak audit + notifikasi. Bila ada yang gagal SETELAH UPDATE,
    //     jawab 500 CONFIRM_LOGGED_INCOMPLETE — JANGAN 200. ---
    //     admin_activity_logs HANYA ditulis bila pengonfirmasi adalah
    //     admin (kolom admin_id tidak bermakna untuk mitra); konfirmasi
    //     mitra tercatat lengkap di payment_events.raw_payload.
    const { error: evErr } = await svc.from("payment_events").insert({
      payment_id: payment.id,
      event_type: "paid",
      gateway_status: `cash_confirmed_by_${confirmedBy}`,
      raw_payload: {
        confirmed_by: caller.id,
        confirmed_by_role: caller.role,
        note,
      },
    });
    let logErr: { message: string } | null = null;
    if (isAdmin) {
      const { error } = await svc.from("admin_activity_logs").insert({
        admin_id: caller.id,
        action: "confirm_cash_payment",
        target_type: "payment",
        target_id: payment.id,
        detail: { amount: payment.amount, note },
      });
      logErr = error;
    }
    const { error: notifErr } = await svc.from("notifications").insert({
      user_id: booking.customer_id,
      booking_id: payment.booking_id,
      title: "Pembayaran tunai diterima",
      body: `Pembayaran tunai untuk pesanan ${booking.booking_code} sudah dikonfirmasi.`,
      type: "payment",
    });

    const firstAuditError = evErr ?? logErr ?? notifErr;
    if (firstAuditError) {
      console.error(
        "[confirm-cash-payment] CONFIRM_LOGGED_INCOMPLETE: status sudah " +
          "paid tetapi pencatatan gagal:",
        firstAuditError.message,
      );
      return error(
        "Pembayaran sudah dikonfirmasi, tetapi pencatatan tidak lengkap",
        500,
        "CONFIRM_LOGGED_INCOMPLETE",
      );
    }

    return json({ payment: updated, confirmed_by: caller.id });
  } catch (e) {
    console.error(
      "[confirm-cash-payment] error:",
      e instanceof Error ? e.message : "unknown",
    );
    return error("Kesalahan server", 500, "INTERNAL_ERROR");
  }
}

if (import.meta.main) {
  serve(handleConfirmCashPayment);
}
