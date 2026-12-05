// SEWAAN — Edge Function: create-payment
// Membuat pembayaran online (Xendit Invoice) untuk satu booking.
// *** SIMULASI SANDBOX SAJA — bukan transaksi sungguhan. ***
// Mode produksi BELUM AKTIF (butuh akun Xendit produksi + dokumen legal).
//
// Alur:
//  1. Pengguna login (JWT) -> booking harus miliknya, status pending/accepted.
//  2. Idempotency: key = booking_id + ':' + method + ':1'. Bila payment
//     dengan key itu sudah ada, kembalikan data yang sama (tanpa buat baru).
//  3. Panggil Xendit Sandbox (POST /v2/invoices) -> invoice_url + expiry.
//  4. Simpan payments (status pending) + payment_events 'created'.
//  5. Klien menampilkan invoice_url / QR dari invoice.
// Tunai TIDAK lewat function ini (dibuat aplikasi, lihat RLS 0002).
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { json, error, handleOptions, readBody } from "../_shared/http.ts";
import { serviceClient, getAuthedUser } from "../_shared/supabase.ts";
import {
  assertSandboxXendit,
  xenditAuthHeader,
  XENDIT_BASE_URL,
  SIMULATION_NOTICE,
} from "../_shared/sandbox_guard.ts";

type Method = "qris" | "virtual_account" | "e_wallet" | "bank_transfer";

serve(async (req) => {
  const opt = handleOptions(req);
  if (opt) return opt;
  try {
    if (req.method !== "POST") return error("Hanya POST", 405);
    const user = await getAuthedUser(req);
    const body = await readBody<{
      booking_id: string;
      method: Method;
      bank_code?: string;
      ewallet_type?: string;
    }>(req);
    if (!body.booking_id || !body.method) {
      return error("booking_id dan method wajib diisi");
    }
    if (!["qris", "virtual_account", "e_wallet", "bank_transfer"].includes(body.method)) {
      return error("method tidak dikenal");
    }

    const key = assertSandboxXendit(); // MENOLAK key produksi.
    const svc = serviceClient();

    // 1. Booking milik pelanggan + status masih bisa dibayar.
    const { data: booking, error: bErr } = await svc
      .from("bookings")
      .select("id, booking_code, customer_id, status, total_price")
      .eq("id", body.booking_id)
      .single();
    if (bErr || !booking) return error("Booking tidak ditemukan", 404);
    if (booking.customer_id !== user.id) {
      return error("Booking ini bukan milik Anda", 403);
    }
    if (!["pending", "accepted"].includes(booking.status)) {
      return error(`Booking berstatus ${booking.status} sudah tidak bisa dibayar`, 409);
    }

    // 2. Idempotency: kembalikan payment yang sudah ada, jangan buat ganda.
    const idempotencyKey = `${booking.id}:${body.method}:1`;
    const { data: existing } = await svc
      .from("payments")
      .select("*")
      .eq("idempotency_key", idempotencyKey)
      .maybeSingle();
    if (existing) {
      return json({
        simulation: true,
        notice: SIMULATION_NOTICE,
        reused: true,
        payment: existing,
      });
    }

    // 3. Buat invoice di Xendit Sandbox.
    const invoiceRes = await fetch(`${XENDIT_BASE_URL}/v2/invoices`, {
      method: "POST",
      headers: {
        Authorization: xenditAuthHeader(key),
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        external_id: idempotencyKey,
        amount: booking.total_price,
        description: `SEWAAN ${booking.booking_code} (SIMULASI)`,
        invoice_duration: 86400, // 24 jam
        payment_methods: [body.method === "qris" ? "QRIS" : body.method === "virtual_account" ? "VIRTUAL_ACCOUNT" : body.method === "e_wallet" ? "EWALLET" : "BANK_TRANSFER"],
        success_redirect_url: "https://sewaan.pages.dev/pembayaran/berhasil",
        failure_redirect_url: "https://sewaan.pages.dev/pembayaran/gagal",
      }),
    });
    if (!invoiceRes.ok) {
      const text = await invoiceRes.text();
      return error(`Xendit Sandbox menolak: ${invoiceRes.status} ${text}`, 502, "XENDIT_ERROR");
    }
    const invoice = await invoiceRes.json();

    // 4. Simpan payment + event.
    const { data: payment, error: pErr } = await svc
      .from("payments")
      .insert({
        booking_id: booking.id,
        method: body.method,
        status: "pending",
        amount: booking.total_price,
        currency: "IDR",
        gateway: "xendit",
        gateway_ref: invoice.id,
        idempotency_key: idempotencyKey,
        expires_at: invoice.expiry_date ?? null,
      })
      .select()
      .single();
    if (pErr) return error(`Gagal menyimpan payment: ${pErr.message}`, 500);
    await svc.from("payment_events").insert({
      payment_id: payment.id,
      event_type: "created",
      gateway_status: invoice.status,
      raw_payload: invoice,
    });

    return json({
      simulation: true,
      notice: SIMULATION_NOTICE,
      payment,
      invoice_url: invoice.invoice_url,
      expiry_date: invoice.expiry_date ?? null,
    });
  } catch (e) {
    return error(e instanceof Error ? e.message : "Kesalahan server", 500);
  }
});
