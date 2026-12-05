// SEWAAN — Edge Function: transition-booking
// Wrapper RPC untuk function SQL transition_booking() (0003).
// Klien TIDAK PERNAH update bookings.status langsung — klien memanggil
// function ini, server yang memutuskan sah/tidak (Phase 1 §5.3).
// Memakai JWT pengguna (RLS + auth.uid() berlaku di dalam function SQL).
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { json, error, handleOptions, readBody } from "../_shared/http.ts";
import { userClient, getAuthedUser } from "../_shared/supabase.ts";

const ALLOWED = [
  "accepted", "rejected", "cancelled", "on_the_way",
  "in_progress", "completed", "disputed",
];

serve(async (req) => {
  const opt = handleOptions(req);
  if (opt) return opt;
  try {
    if (req.method !== "POST") return error("Hanya POST", 405);
    const user = await getAuthedUser(req);
    const body = await readBody<{ booking_id: string; to_status: string; note?: string }>(req);
    if (!body.booking_id || !body.to_status) {
      return error("booking_id dan to_status wajib diisi");
    }
    if (!ALLOWED.includes(body.to_status)) {
      return error(`Status tujuan tidak dikenal: ${body.to_status}`);
    }
    const client = userClient(req);
    const { data, error: rpcErr } = await client.rpc("transition_booking", {
      p_booking_id: body.booking_id,
      p_to_status: body.to_status,
      p_actor_id: user.id,
      p_note: body.note ?? null,
    });
    if (rpcErr) {
      // Transisi ilegal / syarat tidak terpenuhi -> 409, pesan dari SQL.
      return error(rpcErr.message, 409, "TRANSISI_ILEGAL");
    }
    const booking = Array.isArray(data) ? data[0] : data;
    return json({ booking });
  } catch (e) {
    return error(e instanceof Error ? e.message : "Kesalahan server", 500);
  }
});
