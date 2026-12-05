// SEWAAN — Edge Functions: Supabase clients.
// Dua klien:
//  - userClient(req): memakai JWT pengguna (anon key) — RLS berlaku,
//    auth.uid() terisi. Untuk semua operasi atas nama pengguna.
//  - serviceClient(): memakai SERVICE ROLE KEY — BYPASS RLS.
//    HANYA dipakai di dalam function untuk tugas server (webhook,
//    admin, pembayaran). JANGAN PERNAH kirim key ini ke aplikasi klien.
import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2";

export function serviceClient(): SupabaseClient {
  const url = Deno.env.get("SUPABASE_URL");
  const key = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!url || !key) {
    throw new Error("SUPABASE_URL / SUPABASE_SERVICE_ROLE_KEY belum diatur sebagai Secret");
  }
  return createClient(url, key, { auth: { persistSession: false } });
}

export function userClient(req: Request): SupabaseClient {
  const url = Deno.env.get("SUPABASE_URL");
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  if (!url || !anon) {
    throw new Error("SUPABASE_URL / SUPABASE_ANON_KEY belum diatur sebagai Secret");
  }
  return createClient(url, anon, {
    global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
    auth: { persistSession: false },
  });
}

export type AuthedUser = { id: string; email?: string; role?: string };

/** Ambil pengguna dari JWT + peran dari tabel public.users. */
export async function getAuthedUser(req: Request): Promise<AuthedUser> {
  const client = userClient(req);
  const { data, error } = await client.auth.getUser();
  if (error || !data.user) throw new Error("Tidak terautentikasi (JWT tidak valid)");
  const svc = serviceClient();
  const { data: profile } = await svc
    .from("users")
    .select("role")
    .eq("id", data.user.id)
    .single();
  return { id: data.user.id, email: data.user.email, role: profile?.role };
}

export function requireRole(user: AuthedUser, roles: string[]): void {
  if (!user.role || !roles.includes(user.role)) {
    throw new Error(`Peran ${user.role ?? "?"} tidak boleh melakukan aksi ini`);
  }
}
