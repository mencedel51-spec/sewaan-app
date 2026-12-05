// SEWAAN — Edge Function: send-notification
// Mengirim notifikasi IN-APP (baris tabel notifications).
//
// STATUS ZERO BUDGET:
//  - Notifikasi in-app: AKTIF (dipakai sekarang).
//  - Push jarak jauh (FCM): BELUM AKTIF — tidak ada project Firebase,
//    tidak ada service account, tidak ada pengiriman push di function ini.
//    Blok FCM di bawah sengaja DINONAKTIFKAN dan diberi label jelas.
//    Untuk mengaktifkan nanti: buat project Firebase (persetujuan Riki),
//    simpan service account sebagai Secret, lalu ubah FCM_ENABLED.
//  - Aplikasi menampilkan notifikasi in-app + local notification
//    (flutter_local_notifications) saat menerima perubahan via Realtime.
//
// Pemanggil: admin (JWT) atau server lain dengan header
// X-Internal-Key == NOTIFICATION_INTERNAL_KEY (Secret).
import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { json, error, handleOptions, readBody } from "../_shared/http.ts";
import { serviceClient, getAuthedUser } from "../_shared/supabase.ts";

// ============================================================
// FCM: BELUM AKTIF (Zero Budget). JANGAN ubah ke true tanpa
// persetujuan Riki + project Firebase + Secret service account.
// ============================================================
const FCM_ENABLED = false;

serve(async (req) => {
  const opt = handleOptions(req);
  if (opt) return opt;
  try {
    if (req.method !== "POST") return error("Hanya POST", 405);
    // Otorisasi: admin ATAU internal key.
    const internalKey = Deno.env.get("NOTIFICATION_INTERNAL_KEY");
    const provided = req.headers.get("x-internal-key") ?? "";
    let callerIsAdmin = false;
    if (internalKey && provided === internalKey) {
      callerIsAdmin = true; // panggilan internal server-ke-server
    } else {
      const user = await getAuthedUser(req);
      callerIsAdmin = user.role === "admin";
    }
    if (!callerIsAdmin) return error("Hanya admin / sistem yang boleh mengirim notifikasi", 403);

    const body = await readBody<{
      user_id: string;
      booking_id?: string;
      title: string;
      body: string;
      type?: string;
    }>(req);
    if (!body.user_id || !body.title || !body.body) {
      return error("user_id, title, dan body wajib diisi");
    }

    const svc = serviceClient();
    const { data, error: insErr } = await svc
      .from("notifications")
      .insert({
        user_id: body.user_id,
        booking_id: body.booking_id ?? null,
        title: body.title,
        body: body.body,
        type: body.type ?? "system",
        push_sent: false,
      })
      .select()
      .single();
    if (insErr) return error(`Gagal menyimpan notifikasi: ${insErr.message}`, 500);

    // --- Push FCM (BELUM AKTIF) ---
    // Bila FCM_ENABLED true di masa depan, di sinilah FCM Admin SDK
    // dipanggil dengan service account dari Secret, memakai fcm_token
    // dari tabel users, lalu notifications.push_sent diupdate.
    // Saat ini: push_sent tetap false dan push_error menjelaskan status.
    if (!FCM_ENABLED) {
      await svc.from("notifications").update({
        push_error: "FCM BELUM AKTIF (Zero Budget) — notifikasi hanya in-app + lokal",
      }).eq("id", data.id);
    }

    return json({
      notification: { ...data, push_sent: false },
      push: FCM_ENABLED ? "sent" : "BELUM AKTIF — in-app saja",
    });
  } catch (e) {
    return error(e instanceof Error ? e.message : "Kesalahan server", 500);
  }
});
