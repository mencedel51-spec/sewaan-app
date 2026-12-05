// SEWAAN — Edge Function: request-refund
// Mengajukan refund pembayaran online (Xendit) — HANYA admin.
// *** SIMULASI SANDBOX SAJA — bukan transaksi sungguhan. ***
// Status akhir refund ditulis setelah webhook refund diterima, bukan
// saat tombol ditekan (Phase 1 §6.2).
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
    const user = await getAuthedUser(req);
    requireRole(user, ["admin"]);
    const body = await readBody<{ payment_id: string; reason?: string; amount?: number }>(req);
    if (!body.payment_id) return error("payment_id wajib diisi");

    const key = assertSandboxXendit(); // MENOLAK key produksi.
    const svc = serviceClient();
    const { data: payment, error: pErr } = await svc
      .from("payments")
      .select("id, booking_id, method, status, amount, gateway, gateway_ref")
      .eq("id", body.payment_id)
      .single();
    if (pErr || !payment) return error("Payment tidak ditemukan", 404);
    if (payment.method === "cash") {
      return error("Pembayaran tunai tidak ada refund sistem (selesaikan via pengaduan)");
    }
    if (payment.status !== "paid") {
      return error(`Hanya payment berstatus paid yang bisa di-refund (saat ini: ${payment.status})`, 409);
    }
    if (payment.gateway !== "xendit" || !payment.gateway_ref) {
      return error("Payment ini bukan dari Xendit");
    }
    const amount = body.amount ?? payment.amount;
    if (amount <= 0 || amount > payment.amount) {
      return error("Jumlah refund tidak valid");
    }

    const res = await fetch(
      `${XENDIT_BASE_URL}/v2/invoices/${payment.gateway_ref}/refunds`,
      {
        method: "POST",
        headers: {
          Authorization: xenditAuthHeader(key),
          "Content-Type": "application/json",
        },
        body: JSON.stringify({ amount, reason: body.reason ?? "Refund SEWAAN (SIMULASI)" }),
      },
    );
    if (!res.ok) {
      return error(`Xendit Sandbox menolak refund: ${res.status} ${await res.text()}`, 502, "XENDIT_ERROR");
    }
    const refund = await res.json();
    const newStatus = amount === payment.amount ? "refunded" : "partially_refunded";
    await svc.from("payments").update({ status: newStatus }).eq("id", payment.id);
    await svc.from("payment_events").insert({
      payment_id: payment.id,
      event_type: "refunded",
      gateway_status: refund.status ?? "refunded",
      raw_payload: refund,
    });
    await svc.from("admin_activity_logs").insert({
      admin_id: user.id,
      action: "refund_payment",
      target_type: "payment",
      target_id: payment.id,
      detail: { amount, reason: body.reason ?? null, simulation: true },
    });
    return json({ simulation: true, notice: SIMULATION_NOTICE, payment_id: payment.id, status: newStatus, refund });
  } catch (e) {
    return error(e instanceof Error ? e.message : "Kesalahan server", 500);
  }
});
