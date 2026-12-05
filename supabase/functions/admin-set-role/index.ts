// SEWAAN — Edge Function: admin-set-role
// Mengubah role pengguna (customer/partner/admin) — HANYA admin.
// Perubahan dicatat di admin_activity_logs (Phase 1 §3).
// Role juga dicerminkan ke auth app_metadata agar bisa dibaca cepat.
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
    const body = await readBody<{ user_id: string; role: string }>(req);
    if (!body.user_id || !["customer", "partner", "admin"].includes(body.role)) {
      return error("user_id dan role (customer/partner/admin) wajib valid");
    }
    if (body.user_id === admin.id && body.role !== "admin") {
      return error("Admin tidak boleh mencabut role admin dirinya sendiri");
    }

    const svc = serviceClient();
    const { data: target, error: tErr } = await svc
      .from("users")
      .select("id, role")
      .eq("id", body.user_id)
      .single();
    if (tErr || !target) return error("Pengguna tidak ditemukan", 404);

    const { error: uErr } = await svc
      .from("users")
      .update({ role: body.role })
      .eq("id", body.user_id);
    if (uErr) return error(`Gagal mengubah role: ${uErr.message}`, 500);

    // Cerminkan ke auth app_metadata (dipakai RLS cepat / klaim JWT).
    await svc.auth.admin.updateUserById(body.user_id, {
      app_metadata: { role: body.role },
    });

    await svc.from("admin_activity_logs").insert({
      admin_id: admin.id,
      action: "change_role",
      target_type: "user",
      target_id: body.user_id,
      detail: { from: target.role, to: body.role },
    });
    return json({ user_id: body.user_id, from: target.role, to: body.role });
  } catch (e) {
    return error(e instanceof Error ? e.message : "Kesalahan server", 500);
  }
});
