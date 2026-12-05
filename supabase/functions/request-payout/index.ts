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

serve(async (req) => {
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
    });
  } catch (e) {
    return error(e instanceof Error ? e.message : "Kesalahan server", 500);
  }
});
