// SEWAAN — Edge Function: admin-set-role
// Mengubah role pengguna (customer/partner/admin) — HANYA admin.
// Perubahan dicatat di admin_activity_logs (Phase 1 §3).
// Role juga dicerminkan ke auth app_metadata agar bisa dibaca cepat.
//
// PERILAKU ERROR (P2 — 5 Des 2026):
//  * Auth gagal -> 401 UNAUTHENTICATED; bukan admin -> 403 FORBIDDEN
//    (BUKAN 500). Secret env belum diatur -> 500 SERVER_MISCONFIGURED.
//  * Pesan error mentah (DB/Auth) TIDAK PERNAH dikirim ke klien — pesan
//    generik ke klien, detail hanya ke console.error.
//  * Hasil updateUserById dan INSERT admin_activity_logs DIPERIKSA: bila
//    salah satunya gagal SETELAH role diubah di public.users, jawab 500
//    eksplisit (ROLE_AUTH_SYNC_FAILED / ROLE_CHANGE_LOG_FAILED) — JANGAN
//    klaim sukses.
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { json, error, handleOptions, readBody } from "../_shared/http.ts";
import {
  serviceClient,
  getAuthedUser,
  requireRole,
  type AuthedUser,
} from "../_shared/supabase.ts";

export async function handleAdminSetRole(req: Request): Promise<Response> {
  const opt = handleOptions(req);
  if (opt) return opt;
  try {
    if (req.method !== "POST") {
      return error("Hanya POST", 405, "METHOD_NOT_ALLOWED");
    }

    // --- Auth: JWT tidak valid -> 401; bukan admin -> 403 (bukan 500).
    //     Secret env belum diatur adalah misconfig server -> 500.
    let admin: AuthedUser;
    try {
      admin = await getAuthedUser(req);
    } catch (e) {
      const msg = e instanceof Error ? e.message : "";
      if (msg.includes("belum diatur")) {
        console.error("[admin-set-role] secret belum diatur:", msg);
        return error("Kesalahan konfigurasi server", 500, "SERVER_MISCONFIGURED");
      }
      return error("Tidak terautentikasi", 401, "UNAUTHENTICATED");
    }
    try {
      requireRole(admin, ["admin"]);
    } catch {
      return error("Peran tidak diizinkan untuk aksi ini", 403, "FORBIDDEN");
    }

    let body: { user_id: string; role: string };
    try {
      body = await readBody<{ user_id: string; role: string }>(req);
    } catch {
      return error("Body harus JSON yang valid", 400, "INVALID_JSON");
    }
    if (!body.user_id || !["customer", "partner", "admin"].includes(body.role)) {
      return error(
        "user_id dan role (customer/partner/admin) wajib valid",
        400,
        "INVALID_REQUEST",
      );
    }
    if (body.user_id === admin.id && body.role !== "admin") {
      return error(
        "Admin tidak boleh mencabut role admin dirinya sendiri",
        400,
        "SELF_DEMOTE_FORBIDDEN",
      );
    }

    const svc = serviceClient();
    const { data: target, error: tErr } = await svc
      .from("users")
      .select("id, role")
      .eq("id", body.user_id)
      .single();
    if (tErr || !target) {
      return error("Pengguna tidak ditemukan", 404, "USER_NOT_FOUND");
    }

    const { error: uErr } = await svc
      .from("users")
      .update({ role: body.role })
      .eq("id", body.user_id);
    if (uErr) {
      console.error("[admin-set-role] UPDATE users gagal:", uErr.message);
      return error("Gagal mengubah role", 500, "ROLE_UPDATE_FAILED");
    }

    // Cerminkan ke auth app_metadata (dipakai RLS cepat / klaim JWT).
    // HASIL DIPERIKSA: bila gagal, role di public.users SUDAH berubah —
    // jawab 500 eksplisit, jangan klaim sukses.
    const { error: authErr } = await svc.auth.admin.updateUserById(
      body.user_id,
      { app_metadata: { role: body.role } },
    );
    if (authErr) {
      console.error("[admin-set-role] updateUserById gagal:", authErr.message);
      return error(
        "Role diubah di database tetapi gagal dicerminkan ke auth",
        500,
        "ROLE_AUTH_SYNC_FAILED",
      );
    }

    // HASIL DIPERIKSA: bila gagal, role SUDAH berubah — jawab 500
    // eksplisit (audit tidak lengkap), jangan klaim sukses.
    const { error: logErr } = await svc.from("admin_activity_logs").insert({
      admin_id: admin.id,
      action: "change_role",
      target_type: "user",
      target_id: body.user_id,
      detail: { from: target.role, to: body.role },
    });
    if (logErr) {
      console.error(
        "[admin-set-role] INSERT admin_activity_logs gagal:",
        logErr.message,
      );
      return error(
        "Role diubah tetapi pencatatan audit gagal",
        500,
        "ROLE_CHANGE_LOG_FAILED",
      );
    }
    return json({ user_id: body.user_id, from: target.role, to: body.role });
  } catch (e) {
    // Pesan generik ke klien; detail hanya ke log server.
    console.error(
      "[admin-set-role] error:",
      e instanceof Error ? e.message : "unknown",
    );
    return error("Kesalahan server", 500, "INTERNAL_ERROR");
  }
}

if (import.meta.main) {
  serve(handleAdminSetRole);
}
