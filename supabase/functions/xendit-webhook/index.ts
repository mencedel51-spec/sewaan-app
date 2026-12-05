// SEWAAN — Edge Function: xendit-webhook
// Menerima webhook Xendit (invoice PAID / EXPIRED) dan memperbarui payments.
// *** SIMULASI SANDBOX SAJA — bukan transaksi sungguhan. ***
//
// Keamanan (Phase 1 §6.2):
//  1. Verifikasi header X-Callback-Token == XENDIT_WEBHOOK_TOKEN (Secret).
//     Tanpa token yang cocok -> 401, payload dibuang.
//  2. Idempotency: webhook yang sama (gateway mengirim ulang) hanya
//     diproses sekali — dicek dari payment_events + status payment.
//  3. Payload mentah disimpan di payment_events.raw_payload (rekonsiliasi).
//  4. Webhook TIDAK PERNAH diterima aplikasi klien — hanya function ini.
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { json, error, handleOptions, readBody } from "../_shared/http.ts";
import { serviceClient } from "../_shared/supabase.ts";

function tokensEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

serve(async (req) => {
  const opt = handleOptions(req);
  if (opt) return opt;
  try {
    if (req.method !== "POST") return error("Hanya POST", 405);

    // 1. Verifikasi token callback Xendit.
    const expected = Deno.env.get("XENDIT_WEBHOOK_TOKEN");
    const received = req.headers.get("x-callback-token") ?? "";
    if (!expected || !tokensEqual(received, expected)) {
      return error("Token webhook tidak valid", 401, "WEBHOOK_UNAUTHORIZED");
    }

    const payload = await readBody<Record<string, unknown>>(req);
    // Bentuk payload invoice Xendit: { id, external_id, status, ... }
    const gatewayRef = String(payload.id ?? "");
    const externalId = String(payload.external_id ?? "");
    const status = String(payload.status ?? "");
    if (!gatewayRef && !externalId) {
      return error("Payload webhook tidak dikenali (tanpa id/external_id)");
    }

    const svc = serviceClient();
    const { data: payment, error: pErr } = await svc
      .from("payments")
      .select("id, booking_id, status, method")
      .or(`gateway_ref.eq.${gatewayRef},idempotency_key.eq.${externalId}`)
      .maybeSingle();
    if (pErr || !payment) {
      // Gateway mengirim event untuk payment yang bukan milik kita:
      // catat 200 agar tidak retry tanpa henti, tapi jangan proses.
      return json({ received: true, processed: false, reason: "payment tidak ditemukan" });
    }

    // 2. Idempotency: event webhook yang sama sudah pernah dicatat?
    const eventType = status === "PAID" ? "paid" : status === "EXPIRED" ? "expired" : "webhook_received";
    const { data: dup } = await svc
      .from("payment_events")
      .select("id")
      .eq("payment_id", payment.id)
      .eq("event_type", eventType)
      .eq("gateway_status", status)
      .maybeSingle();
    if (dup) {
      return json({ received: true, processed: false, reason: "duplikat webhook, sudah diproses" });
    }

    await svc.from("payment_events").insert({
      payment_id: payment.id,
      event_type: "webhook_received",
      gateway_status: status,
      raw_payload: payload,
    });

    // 3. Perbarui status payment (hanya sekali — bila sudah final, jangan ubah).
    if (status === "PAID" && payment.status !== "paid") {
      await svc.from("payments").update({ status: "paid", paid_at: new Date().toISOString() }).eq("id", payment.id);
      await svc.from("payment_events").insert({
        payment_id: payment.id,
        event_type: "paid",
        gateway_status: status,
        raw_payload: payload,
      });
      // Notifikasi in-app ke pelanggan + mitra (FCM BELUM AKTIF).
      const { data: booking } = await svc
        .from("bookings")
        .select("customer_id, partner_id, booking_code")
        .eq("id", payment.booking_id)
        .single();
      if (booking) {
        await svc.from("notifications").insert([
          {
            user_id: booking.customer_id,
            booking_id: payment.booking_id,
            title: "Pembayaran diterima",
            body: `Pembayaran pesanan ${booking.booking_code} sudah diterima (SIMULASI).`,
            type: "payment",
          },
        ]);
      }
    } else if (status === "EXPIRED" && ["unpaid", "pending"].includes(payment.status)) {
      await svc.from("payments").update({ status: "expired" }).eq("id", payment.id);
      await svc.from("payment_events").insert({
        payment_id: payment.id,
        event_type: "expired",
        gateway_status: status,
        raw_payload: payload,
      });
    }

    return json({ received: true, processed: true });
  } catch (e) {
    return error(e instanceof Error ? e.message : "Kesalahan server", 500);
  }
});
