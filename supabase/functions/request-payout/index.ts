// SEWAAN — Edge Function: request-payout
// Mengajukan pencairan komisi mitra via Xendit Disbursement — HANYA admin.
// *** SIMULASI SANDBOX SAJA — bukan transaksi sungguhan. ***
// Pencairan OTOMATIS terjadwal BELUM AKTIF; v1 = pengajuan manual mitra
// + persetujuan admin di sini (Phase 1 §6.3).
//
// Syarat: komisi payout_status='pending', rekening mitra terverifikasi
// (tabel partner_payout_accounts, migrasi 0005), key Xendit sandbox.
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { json, error, handleOptions, readBody } from "../_shared/http.ts";
import { serviceClient, getAuthedUser, requireRole } from "../_shared/supabase.ts";
import {
  assertSandboxXendit,
  xenditAuthHeader,
  XENDIT_BASE_URL,
  SIMULATION_NOTICE,
} from "../_shared/sandbox_guard.ts";

// ============================================================
// Handler (diekspos untuk Deno.test; serve() di bawah)
// ============================================================
export async function handleRequestPayout(req: Request): Promise<Response> {
  const opt = handleOptions(req);
  if (opt) return opt;
  try {
    if (req.method !== "POST") return error("Hanya POST", 405);
    const admin = await getAuthedUser(req);
    requireRole(admin, ["admin"]);
    const body = await readBody<{ commission_id: string }>(req);
    if (!body.commission_id) return error("commission_id wajib diisi");

    const key = assertSandboxXendit(); // MENOLAK key produksi.
    const svc = serviceClient();
    const { data: com, error: cErr } = await svc
      .from("commissions")
      .select("id, booking_id, partner_id, partner_amount, payout_status")
      .eq("id", body.commission_id)
      .single();
    if (cErr || !com) return error("Komisi tidak ditemukan", 404);
    if (com.payout_status !== "pending") {
      return error(`Komisi sudah berstatus ${com.payout_status}`, 409);
    }
    if (com.partner_amount <= 0) {
      return error("Jumlah pencairan Rp0 — tidak ada yang dicairkan");
    }

    // --- E-H1 — DETEKSI SAJA, BUKAN PENOLAKAN (6 Des 2026) ---
    // Temuan E-H1: komisi bisa terbentuk lewat transition_booking tanpa
    // pembayaran apa pun (cabang completed tidak memeriksa payments).
    // Di sini kami HANYA mendeteksi: bila booking komisi ini tidak punya
    // payment berstatus 'paid', catat console.warn + sertakan flag
    // `unpaid_commission_detected: true` di respons sukses — tetapi
    // payout TETAP DILANJUTKAN seperti sebelumnya. Penolakan penuh
    // (menolak payout atas komisi tanpa payment paid) MENUNGGU keputusan
    // kebijakan Riki; JANGAN mengubah blok ini menjadi penolakan tanpa
    // keputusan itu. Nilai flag: true = tidak ada payment paid; false =
    // ada payment paid; null = pemeriksaan gagal (status tidak diketahui,
    // lihat console.error) — null BUKAN berarti "sudah dibayar".
    let unpaidCommissionDetected: boolean | null = null;
    const { data: paidPayments, error: paidErr } = await svc
      .from("payments")
      .select("id")
      .eq("booking_id", com.booking_id)
      .eq("status", "paid")
      .limit(1);
    if (paidErr) {
      console.error(
        "[request-payout] E-H1: pemeriksaan payment paid gagal:",
        paidErr.message,
      );
    } else {
      unpaidCommissionDetected = (paidPayments?.length ?? 0) === 0;
      if (unpaidCommissionDetected) {
        console.warn(
          "[request-payout] E-H1: komisi tanpa payment paid — " +
            `commission ${com.id} booking ${com.booking_id} ` +
            "dicairkan tanpa pembayaran lunas (payout TETAP dilanjutkan; " +
            "penolakan menunggu keputusan Riki).",
        );
      }
    }

    const { data: account } = await svc
      .from("partner_payout_accounts")
      .select("bank_code, account_number, account_holder_name, is_verified")
      .eq("partner_id", com.partner_id)
      .eq("is_default", true)
      .maybeSingle();
    if (!account) {
      return error("Mitra belum mengatur rekening pencairan", 422, "NO_PAYOUT_ACCOUNT");
    }
    if (!account.is_verified) {
      return error("Rekening mitra belum diverifikasi admin", 422, "PAYOUT_ACCOUNT_UNVERIFIED");
    }

    const idempotencyKey = `payout:${com.id}`;
    const res = await fetch(`${XENDIT_BASE_URL}/v2/disbursements`, {
      method: "POST",
      headers: {
        Authorization: xenditAuthHeader(key),
        "Content-Type": "application/json",
        "X-IDEMPOTENCY-KEY": idempotencyKey,
      },
      body: JSON.stringify({
        reference_id: idempotencyKey,
        amount: com.partner_amount,
        bank_code: account.bank_code,
        account_number: account.account_number,
        account_holder_name: account.account_holder_name,
        description: `SEWAAN payout ${com.booking_id} (SIMULASI)`,
      }),
    });
    if (!res.ok) {
      return error(`Xendit Sandbox menolak disbursement: ${res.status} ${await res.text()}`, 502, "XENDIT_ERROR");
    }
    const disb = await res.json();
    await svc.from("commissions").update({
      payout_status: "requested",
      payout_ref: disb.id ?? disb.reference_id ?? idempotencyKey,
    }).eq("id", com.id);
    await svc.from("admin_activity_logs").insert({
      admin_id: admin.id,
      action: "request_payout",
      target_type: "commission",
      target_id: com.id,
      detail: { amount: com.partner_amount, simulation: true, disbursement_ref: disb.id ?? null },
    });
    return json({
      simulation: true,
      notice: SIMULATION_NOTICE,
      commission_id: com.id,
      payout_status: "requested",
      payout_ref: disb.id ?? idempotencyKey,
      // E-H1: flag deteksi saja (lihat komentar di atas) — true berarti
      // komisi ini dicairkan tanpa payment paid; penolakan penuh menunggu
      // keputusan Riki.
      unpaid_commission_detected: unpaidCommissionDetected,
    });
  } catch (e) {
    return error(e instanceof Error ? e.message : "Kesalahan server", 500);
  }
}

if (import.meta.main) {
  serve(handleRequestPayout);
}
