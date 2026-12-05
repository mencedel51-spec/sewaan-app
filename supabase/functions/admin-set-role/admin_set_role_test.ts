// Deno.test admin-set-role (handler, mock Supabase di level fetch).
// TIDAK ADA jaringan nyata dan TIDAK ADA Edge Function sungguhan / deploy
// dalam test ini. Dijalankan:
//   deno test --allow-all supabase/functions/admin-set-role/
//
// CAKUPAN (P2, 5 Des 2026): kegagalan auth -> 401/403 (BUKAN 500);
// pesan error DB/Auth mentah TIDAK BOLEH bocor ke klien; hasil
// updateUserById dan INSERT admin_activity_logs DIPERIKSA — bila gagal
// setelah role diubah, jawab 500 eksplisit, jangan klaim sukses.
import {
  assertEquals,
  assert,
} from "https://deno.land/std@0.224.0/assert/mod.ts";
import {
  setupEnv,
  installFetchStub,
  resetStub,
  callSetRole,
  callSetRoleRaw,
  runWithoutServiceKey,
  stub,
  ADMIN_ID,
  TARGET_ID,
  OTHER_ADMIN_ID,
} from "./test_helpers.ts";

setupEnv();
installFetchStub();

Deno.test("happy path: role diubah, auth dicerminkan, log dicatat", async () => {
  resetStub();
  const { status, body } = await callSetRole({ user_id: TARGET_ID, role: "partner" });
  assertEquals(status, 200);
  assertEquals(body["user_id"], TARGET_ID);
  assertEquals(body["from"], "customer");
  assertEquals(body["to"], "partner");
  assertEquals(stub.users.get(TARGET_ID), "partner");
  assertEquals(stub.authSyncs.length, 1);
  assertEquals(stub.authSyncs[0].userId, TARGET_ID);
  assertEquals(stub.authSyncs[0].appMetadata["role"], "partner");
  assertEquals(stub.logInserts.length, 1);
  const log = stub.logInserts[0];
  assertEquals(log["action"], "change_role");
  assertEquals(log["target_id"], TARGET_ID);
  assertEquals((log["detail"] as Record<string, unknown>)["from"], "customer");
  assertEquals((log["detail"] as Record<string, unknown>)["to"], "partner");
});

Deno.test("JWT tidak valid -> 401 UNAUTHENTICATED (bukan 500)", async () => {
  resetStub();
  stub.authUser = null;
  const { status, body } = await callSetRole({ user_id: TARGET_ID, role: "partner" });
  assertEquals(status, 401);
  assertEquals(body["code"], "UNAUTHENTICATED");
  assertEquals(stub.users.get(TARGET_ID), "customer");
  assertEquals(stub.logInserts.length, 0);
});

Deno.test("bukan admin -> 403 FORBIDDEN (bukan 500)", async () => {
  resetStub();
  stub.callerRole = "customer";
  const { status, body } = await callSetRole({ user_id: TARGET_ID, role: "partner" });
  assertEquals(status, 403);
  assertEquals(body["code"], "FORBIDDEN");
  assertEquals(stub.users.get(TARGET_ID), "customer");
  assertEquals(stub.logInserts.length, 0);
});

Deno.test("profil pemanggil tidak ada -> 403 FORBIDDEN (bukan 500)", async () => {
  resetStub();
  stub.callerRole = null;
  const { status, body } = await callSetRole({ user_id: TARGET_ID, role: "partner" });
  assertEquals(status, 403);
  assertEquals(body["code"], "FORBIDDEN");
});

Deno.test("service key tidak ada -> 500 SERVER_MISCONFIGURED tanpa bocor detail", async () => {
  resetStub();
  const { status, body } = await runWithoutServiceKey(() =>
    callSetRole({ user_id: TARGET_ID, role: "partner" })
  );
  assertEquals(status, 500);
  assertEquals(body["code"], "SERVER_MISCONFIGURED");
  assertEquals(body["error"], "Kesalahan konfigurasi server");
  assert(!(JSON.stringify(body)).includes("TEST_ONLY_FAKE"));
  assert(!(JSON.stringify(body)).includes("SUPABASE_SERVICE_ROLE_KEY"));
  assertEquals(stub.users.get(TARGET_ID), "customer");
});

Deno.test("UPDATE users gagal -> 500 ROLE_UPDATE_FAILED, pesan generik, role tidak berubah", async () => {
  resetStub();
  stub.failUserUpdate = true;
  const { status, body } = await callSetRole({ user_id: TARGET_ID, role: "partner" });
  assertEquals(status, 500);
  assertEquals(body["code"], "ROLE_UPDATE_FAILED");
  assertEquals(body["error"], "Gagal mengubah role");
  // Pesan mentah stub/DB tidak bocor.
  assert(!(body["error"] as string).includes("STUB_UPDATE_FAILED"));
  assertEquals(stub.users.get(TARGET_ID), "customer");
  assertEquals(stub.authSyncs.length, 0);
  assertEquals(stub.logInserts.length, 0);
});

Deno.test("updateUserById gagal -> 500 ROLE_AUTH_SYNC_FAILED, jangan klaim sukses", async () => {
  resetStub();
  stub.failAuthSync = true;
  const { status, body } = await callSetRole({ user_id: TARGET_ID, role: "partner" });
  assertEquals(status, 500);
  assertEquals(body["code"], "ROLE_AUTH_SYNC_FAILED");
  // Role di public.users SUDAH berubah — respons harus jujur 500, bukan
  // 200, agar pemanggil tahu sinkronisasi auth belum terjadi.
  assertEquals(stub.users.get(TARGET_ID), "partner");
  assertEquals(stub.authSyncs.length, 0);
  assertEquals(stub.logInserts.length, 0);
  assert(!(body["error"] as string).includes("STUB_AUTH_FAILED"));
});

Deno.test("INSERT log gagal -> 500 ROLE_CHANGE_LOG_FAILED, jangan klaim sukses", async () => {
  resetStub();
  stub.failLogInsert = true;
  const { status, body } = await callSetRole({ user_id: TARGET_ID, role: "partner" });
  assertEquals(status, 500);
  assertEquals(body["code"], "ROLE_CHANGE_LOG_FAILED");
  // Role + auth SUDAH berubah, tetapi audit tidak tercatat — respons
  // harus 500 eksplisit, bukan 200.
  assertEquals(stub.users.get(TARGET_ID), "partner");
  assertEquals(stub.authSyncs.length, 1);
  assertEquals(stub.logInserts.length, 0);
  assert(!(body["error"] as string).includes("STUB_LOG_FAILED"));
});

Deno.test("target tidak ditemukan -> 404 USER_NOT_FOUND", async () => {
  resetStub();
  const { status, body } = await callSetRole({ user_id: "tidak-ada", role: "partner" });
  assertEquals(status, 404);
  assertEquals(body["code"], "USER_NOT_FOUND");
});

Deno.test("admin mencabut role dirinya sendiri -> 400 SELF_DEMOTE_FORBIDDEN", async () => {
  resetStub();
  const { status, body } = await callSetRole({ user_id: ADMIN_ID, role: "customer" });
  assertEquals(status, 400);
  assertEquals(body["code"], "SELF_DEMOTE_FORBIDDEN");
  assertEquals(stub.users.get(ADMIN_ID), "admin");
});

Deno.test("admin lain boleh diubah perannya oleh admin", async () => {
  resetStub();
  const { status, body } = await callSetRole({ user_id: OTHER_ADMIN_ID, role: "customer" });
  assertEquals(status, 200);
  assertEquals(body["from"], "admin");
  assertEquals(body["to"], "customer");
  assertEquals(stub.users.get(OTHER_ADMIN_ID), "customer");
});

Deno.test("JSON body tidak valid -> 400 INVALID_JSON", async () => {
  resetStub();
  const { status, body } = await callSetRoleRaw("{bukan json");
  assertEquals(status, 400);
  assertEquals(body["code"], "INVALID_JSON");
  assertEquals(stub.users.get(TARGET_ID), "customer");
});

Deno.test("method bukan POST -> 405 METHOD_NOT_ALLOWED", async () => {
  resetStub();
  const { handleAdminSetRole } = await import("./index.ts");
  const res = await handleAdminSetRole(
    new Request("https://test.supabase.co/functions/v1/admin-set-role", {
      method: "GET",
    }),
  );
  assertEquals(res.status, 405);
  assertEquals(stub.users.get(TARGET_ID), "customer");
});
