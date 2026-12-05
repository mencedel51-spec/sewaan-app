// SEWAAN — Edge Function: confirm-manual-payment
// Admin mengonfirmasi pembayaran TRANSFER BANK MANUAL.
// *** BUKAN pembayaran gateway: tidak ada webhook, tidak ada Xendit. ***
//
// Alur transfer manual (migrasi 0006):
//  1. Pelanggan pilih "Transfer Bank" -> payments (bank_transfer, manual).
//  2. Pelanggan transfer ke rekening di platform_settings, lalu menandai
//     "Saya sudah transfer" + boleh unggah bukti (bucket payment_proofs).
//  3. ADMIN memeriksa mutasi rekening + bukti, lalu memanggil function ini.
//     HANYA function ini yang boleh mengubah status manual jadi 'paid'.
//  4. Dicatat: payment_events 'paid' + admin_activity_logs.
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { json, error, handleOptions, readBody } from "../_shared/http.ts";
import { serviceClient, getAuthedUser, requireRole } from "../_shared/supabase.ts";

serve(async (req) => {
  const opt = handleOptions(req);
  if (opt) return opt;
  try {
    if (req.method !== "POST") return error("Hanya POST", 405);
    const admin = await getAuthedUser(req);
    requireRole(admin, ["admin"]);
    const body = await readBody<{ payment_id: string; note?: string }>(req);
    if (!body.payment_id) return error("payment_id wajib diisi");

    const svc = serviceClient();
    const { data: payment, error: pErr } = await svc
      .from("payments")
      .select("id, booking_id, method, gateway, status, amount, proof_storage_path")
      .eq("id", body.payment_id)
      .single();
    if (pErr || !payment) return error("Payment tidak ditemukan", 404);
    if (payment.method !== "bank_transfer" || payment.gateway !== "manual") {
      return error("Function ini hanya untuk transfer bank MANUAL (bukan gateway)", 422);
    }
    if (!["unpaid", "pending"].includes(payment.status)) {
      return error(`Payment sudah berstatus ${payment.status}`, 409);
    }

    const { data: updated, error: uErr } = await svc
      .from("payments")
      .update({
        status: "paid",
        paid_at: new Date().toISOString(),
        confirmed_by: admin.id,
      })
      .eq("id", payment.id)
      .select()
      .single();
    if (uErr) return error(`Gagal mengonfirmasi: ${uErr.message}`, 500);

    await svc.from("payment_events").insert({
      payment_id: payment.id,
      event_type: "paid",
      gateway_status: "manual_transfer_confirmed_by_admin",
      raw_payload: {
        confirmed_by: admin.id,
        note: body.note ?? null,
        proof_storage_path: payment.proof_storage_path ?? null,
      },
    });
    await svc.from("admin_activity_logs").insert({
      admin_id: admin.id,
      action: "confirm_manual_payment",
      target_type: "payment",
      target_id: payment.id,
      detail: { amount: payment.amount, note: body.note ?? null },
    });

    // Beri tahu pelanggan (in-app; FCM BELUM AKTIF).
    const { data: booking } = await svc
      .from("bookings")
      .select("customer_id, booking_code")
      .eq("id", payment.booking_id)
      .single();
    if (booking) {
      await svc.from("notifications").insert({
        user_id: booking.customer_id,
        booking_id: payment.booking_id,
        title: "Transfer diterima",
        body: `Transfer bank untuk pesanan ${booking.booking_code} sudah dikonfirmasi admin.`,
        type: "payment",
      });
    }
    return json({ payment: updated, confirmed_by: admin.id });
  } catch (e) {
    return error(e instanceof Error ? e.message : "Kesalahan server", 500);
  }
});
