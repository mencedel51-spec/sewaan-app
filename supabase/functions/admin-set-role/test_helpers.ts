// Helper + mock Supabase (fetch stub) untuk Deno.test admin-set-role.
// BUKAN file test (tidak bernama *_test.ts). Semua secret di sini adalah
// nilai PALSU yang jelas-jelas hanya untuk pengujian lokal
// ("TEST_ONLY_FAKE_..."), BUKAN kredensial asli.
//
// CARA KERJA MOCK: supabase-js berkomunikasi lewat fetch (PostgREST +
// GoTrue), jadi stub mengganti globalThis.fetch dan menjawab sesuai state
// mock di bawah. TIDAK ADA jaringan nyata dan TIDAK ADA Edge Function
// sungguhan yang dijalankan dalam test ini. Dijalankan:
//   deno test --allow-all supabase/functions/admin-set-role/
import { handleAdminSetRole } from "./index.ts";

export const SUPABASE_URL = "https://test.supabase.co";
export const ADMIN_ID = "11111111-1111-1111-1111-111111111111";
export const ADMIN_EMAIL = "admin@test.local";
export const TARGET_ID = "22222222-2222-2222-2222-222222222222";
export const OTHER_ADMIN_ID = "33333333-3333-3333-3333-333333333333";

export const stub = {
  /** null -> GoTrue /auth/v1/user menjawab 401 (JWT tidak valid). */
  authUser: { id: ADMIN_ID, email: ADMIN_EMAIL } as {
    id: string;
    email: string;
  } | null,
  /** Peran pemanggil dari tabel public.users (null -> tidak ada profil). */
  callerRole: "admin" as "admin" | "customer" | null,
  /** Tabel public.users (id -> role) untuk target + pemanggil. */
  users: new Map<string, string>(),
  /** Bila true, PATCH /rest/v1/users dijawab 500 (UPDATE gagal). */
  failUserUpdate: false,
  /** Bila true, PUT /auth/v1/admin/users/:id dijawab 500. */
  failAuthSync: false,
  /** Bila true, POST /rest/v1/admin_activity_logs dijawab 500. */
  failLogInsert: false,
  /** Pencatatan updateUserById yang berhasil (userId + app_metadata). */
  authSyncs: [] as { userId: string; appMetadata: Record<string, unknown> }[],
  /** Semua INSERT admin_activity_logs yang berhasil dicatat. */
  logInserts: [] as Record<string, unknown>[],
  /** Semua URL fetch yang masuk (method + url). */
  requests: [] as string[],
};

export function setupEnv(): void {
  Deno.env.set("SUPABASE_URL", SUPABASE_URL);
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "TEST_ONLY_FAKE_SERVICE_ROLE_KEY");
  Deno.env.set("SUPABASE_ANON_KEY", "TEST_ONLY_FAKE_ANON_KEY");
}

/** Reset state mock ke skenario default (admin memanggil, target customer). */
export function resetStub(): void {
  stub.authUser = { id: ADMIN_ID, email: ADMIN_EMAIL };
  stub.callerRole = "admin";
  stub.users = new Map([
    [ADMIN_ID, "admin"],
    [TARGET_ID, "customer"],
    [OTHER_ADMIN_ID, "admin"],
  ]);
  stub.failUserUpdate = false;
  stub.failAuthSync = false;
  stub.failLogInsert = false;
  stub.authSyncs = [];
  stub.logInserts = [];
  stub.requests = [];
}

const origFetch = globalThis.fetch;

function jsonRes(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function isSingle(req: Request): boolean {
  return (req.headers.get("Accept") ?? "").includes(
    "application/vnd.pgrst.object+json",
  );
}

function singleResponse(rows: unknown[], req: Request): Response {
  if (!isSingle(req)) return jsonRes(rows);
  if (rows.length === 1) return jsonRes(rows[0]);
  return jsonRes(
    {
      code: "PGRST116",
      message: "JSON object requested, multiple (or no) rows returned",
      details: `Results contain ${rows.length} rows`,
      hint: null,
    },
    406,
  );
}

export function installFetchStub(): void {
  globalThis.fetch = (async (
    input: string | URL | Request,
    init?: RequestInit,
  ) => {
    const req = input instanceof Request
      ? input
      : new Request(input, init);
    const url = new URL(req.url);
    const method = (init?.method ?? req.method ?? "GET").toUpperCase();
    stub.requests.push(`${method} ${url.pathname}${url.search}`);

    // --- GoTrue: GET /auth/v1/user (dipakai getAuthedUser) ---
    if (url.pathname === "/auth/v1/user") {
      if (!stub.authUser) {
        return jsonRes({ error: "invalid JWT (stub)" }, 401);
      }
      return jsonRes({
        id: stub.authUser.id,
        email: stub.authUser.email,
        aud: "authenticated",
        role: "authenticated",
        created_at: "2026-01-01T00:00:00Z",
        updated_at: "2026-01-01T00:00:00Z",
      });
    }

    // --- GoTrue Admin: PUT /auth/v1/admin/users/:id (updateUserById) ---
    const adminUserMatch = url.pathname.match(/^\/auth\/v1\/admin\/users\/(.+)$/);
    if (adminUserMatch && method === "PUT") {
      if (stub.failAuthSync) {
        return jsonRes(
          { message: "updateUserById gagal (stub)", code: "STUB_AUTH_FAILED" },
          500,
        );
      }
      const body = JSON.parse(await req.text()) as {
        app_metadata?: Record<string, unknown>;
      };
      stub.authSyncs.push({
        userId: decodeURIComponent(adminUserMatch[1]),
        appMetadata: body.app_metadata ?? {},
      });
      return jsonRes({
        user: {
          id: decodeURIComponent(adminUserMatch[1]),
          app_metadata: body.app_metadata ?? {},
        },
      });
    }

    if (!url.pathname.startsWith("/rest/v1/")) {
      throw new Error("fetch tak terduga dalam test: " + req.url);
    }
    const table = url.pathname.replace("/rest/v1/", "");

    // --- users: profil pemanggil + target (getAuthedUser + lookup) ---
    if (table === "users") {
      const id = url.searchParams.get("id")?.replace(/^eq\./, "") ?? null;
      if (method === "GET") {
        // Profil pemanggil (id = ADMIN_ID) memakai stub.callerRole agar
        // tes "bukan admin" dapat mensimulasikan pemanggil customer;
        // target lain memakai peta users.
        let role: string | undefined;
        if (id === ADMIN_ID) {
          role = stub.callerRole ?? undefined;
        } else {
          role = id ? stub.users.get(id) : undefined;
        }
        if (role === undefined) return singleResponse([], req);
        return singleResponse([{ id, role }], req);
      }
      if (method === "PATCH") {
        if (stub.failUserUpdate) {
          return jsonRes(
            { message: "UPDATE users gagal (stub)", code: "STUB_UPDATE_FAILED" },
            500,
          );
        }
        if (!id || !stub.users.has(id)) return singleResponse([], req);
        const patch = JSON.parse(await req.text()) as { role?: string };
        if (patch.role) stub.users.set(id, patch.role);
        return singleResponse([{ id, role: stub.users.get(id) }], req);
      }
    }

    // --- admin_activity_logs: INSERT jejak audit ---
    if (table === "admin_activity_logs" && method === "POST") {
      if (stub.failLogInsert) {
        return jsonRes(
          { message: "insert log gagal (stub)", code: "STUB_LOG_FAILED" },
          500,
        );
      }
      const body = JSON.parse(await req.text()) as unknown;
      const rows = Array.isArray(body) ? body : [body];
      for (const r of rows) {
        stub.logInserts.push(r as Record<string, unknown>);
      }
      return new Response(JSON.stringify(rows), {
        status: 201,
        headers: { "Content-Type": "application/json" },
      });
    }

    throw new Error(`fetch tak terduga dalam test: ${method} ${req.url}`);
  }) as typeof fetch;
}

export function restoreFetch(): void {
  globalThis.fetch = origFetch;
}

/** JWT palsu yang bisa di-decode (exp jauh di masa depan). */
export function fakeJwt(sub: string): string {
  const b64 = (o: unknown) =>
    btoa(JSON.stringify(o))
      .replaceAll("+", "-")
      .replaceAll("/", "_")
      .replaceAll("=", "");
  return `${b64({ alg: "none", typ: "JWT" })}.${b64({ sub, exp: 9999999999, role: "authenticated" })}.TEST_ONLY_FAKE_SIGNATURE`;
}

function setRoleRequest(
  body: unknown,
  opts: { token?: string | null; rawBody?: string } = {},
): Request {
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
  };
  const token = opts.token === undefined ? fakeJwt(ADMIN_ID) : opts.token;
  if (token) headers["Authorization"] = `Bearer ${token}`;
  return new Request(
    `${SUPABASE_URL}/functions/v1/admin-set-role`,
    {
      method: "POST",
      headers,
      body: opts.rawBody ?? JSON.stringify(body),
    },
  );
}

export async function callSetRole(
  body: unknown,
  opts: { token?: string | null } = {},
): Promise<{ status: number; body: Record<string, unknown> }> {
  const res = await handleAdminSetRole(setRoleRequest(body, opts));
  const text = await res.text();
  let parsed: Record<string, unknown>;
  try {
    parsed = JSON.parse(text) as Record<string, unknown>;
  } catch {
    parsed = { _raw: text };
  }
  return { status: res.status, body: parsed };
}

/** Panggil handler dengan body MENTAH (untuk JSON tidak valid). */
export async function callSetRoleRaw(
  rawBody: string,
): Promise<{ status: number; body: Record<string, unknown> }> {
  const res = await handleAdminSetRole(
    setRoleRequest(null, { rawBody }),
  );
  const text = await res.text();
  let parsed: Record<string, unknown>;
  try {
    parsed = JSON.parse(text) as Record<string, unknown>;
  } catch {
    parsed = { _raw: text };
  }
  return { status: res.status, body: parsed };
}

/** Jalankan fn dengan SUPABASE_SERVICE_ROLE_KEY DIHAPUS dari env, lalu
    kembalikan env seperti semula — untuk menguji SERVER_MISCONFIGURED. */
export async function runWithoutServiceKey<T>(fn: () => Promise<T>): Promise<T> {
  Deno.env.delete("SUPABASE_SERVICE_ROLE_KEY");
  try {
    return await fn();
  } finally {
    setupEnv();
  }
}
