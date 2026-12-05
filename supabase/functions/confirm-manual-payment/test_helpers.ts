// Helper + mock Supabase (fetch stub) untuk Deno.test
// confirm-manual-payment. BUKAN file test (tidak bernama *_test.ts).
// Semua secret di sini adalah nilai PALSU yang jelas-jelas hanya untuk
// pengujian lokal ("TEST_ONLY_FAKE_..."), BUKAN kredensial asli.
//
// CARA KERJA MOCK (pola yang sama seperti tile-proxy/test_helpers.ts):
// supabase-js berkomunikasi lewat fetch (PostgREST + GoTrue), jadi stub
// mengganti globalThis.fetch dan menjawab sesuai state mock di bawah.
// TIDAK ADA jaringan nyata dan TIDAK ADA Edge Function sungguhan yang
// dijalankan dalam test ini. Dijalankan:
//   deno test --allow-all supabase/functions/confirm-manual-payment/
//
// BATASAN MOCK (penting, lihat juga catatan di file *_test.ts):
// - Rute PATCH payments di bawah ini MENIRUKAN semantik PostgREST untuk
//   SATU request PATCH (UPDATE ... WHERE status IN (...) + RETURNING).
//   SEJAK A-H1 handler TIDAK LAGI mengirim PATCH — guard status kini
//   hidup di DALAM RPC confirm_manual_payment (SELECT ... FOR UPDATE +
//   UPDATE ... WHERE status IN (...)), dan emulasi atomiknya ada di
//   rpc_test_helpers.ts (computeConfirmResult). Rute PATCH dipertahankan
//   untuk kelengkapan stub; tes A-H1 menegaskan TIDAK ADA PATCH yang
//   dikirim handler. Atomisitas Postgres sungguhan tetap butuh tes SQL
//   (/tmp/phase1/a-h1-tests.sql + a-h1-concurrency.sh) dan tes Cloud
//   (S10 di plan v2).

import { handleConfirmManualPayment } from "./index.ts";

export const SUPABASE_URL = "https://test.supabase.co";export const ADMIN_ID = "admin-1";
export const ADMIN_EMAIL = "admin@test.local";
export const CUSTOMER_ID = "cust-1";
export const OTHER_CUSTOMER_ID = "cust-2";
export const BOOKING_ID = "book-1";
export const PAYMENT_ID = "pay-1";
export const PAYMENT_ID_2 = "pay-2";
export const BOOKING_CODE = "SWN-001";
export const AMOUNT = 150000;
export const PROOF_PATH = "cust-1/book-1.jpg";

export type MockPayment = {
  id: string;
  booking_id: string;
  method: string;
  gateway: string;
  status: string;
  amount: number;
  proof_storage_path: string | null;
  /** Diisi RPC confirm (SQL + mock) saat status jadi paid. */
  paid_at?: string;
  /** Diisi RPC confirm (SQL + mock): admin yang mengonfirmasi. */
  confirmed_by?: string;
};

export type MockBooking = {
  id: string;
  customer_id: string;
  total_price: number;
  booking_code: string;
};

export type MockStorageObject = {
  bucket_id: string;
  name: string;
  owner_id: string;
};

export type InsertRecord = { table: string; row: unknown };

export const stub = {
  /** null -> GoTrue /auth/v1/user menjawab 401 (JWT tidak valid). */
  authUser: { id: ADMIN_ID, email: ADMIN_EMAIL } as {
    id: string;
    email: string;
  } | null,
  /** null -> tidak ada baris profil (role undefined -> 403). */
  profileRole: "admin" as "admin" | "customer" | null,
  payments: new Map<string, MockPayment>(),
  bookings: new Map<string, MockBooking>(),
  objects: [] as MockStorageObject[],
  /** Bila diisi, INSERT ke tabel ini dijawab 500 (simulasi gagal audit). */
  failInsert: null as
    | "payment_events"
    | "admin_activity_logs"
    | "notifications"
    | null,
  // --- Sakelar mock mode-gagal handler (P2 — 5 Des 2026) -----------------
  // Dipakai confirm_handler_failure_modes_test.ts. Rute RPC di stub ini
  // HANYA melayani sakelar di bawah; bila tidak ada sakelar aktif, RPC
  // menjawab {verified:true} (BUKAN emulasi setia — emulasi setia dari
  // state stub ada di rpc_test_helpers.ts milik P0; JANGAN menduplikasi
  // logika itu di sini agar tidak divergen).
  /** Bila diisi, POST /rest/v1/rpc/verify_payment_proof dijawab HTTP 500. */
  rpcError: null as { message: string; code?: string } | null,
  /** Bila true, RPC melempar Error timeout (fetch reject). */
  rpcTimeout: false,
  /** Bila diisi, RPC mengembalikan hasil ini apa adanya (override). */
  rpcResult: null as { verified: boolean; reason?: string } | null,
  /** Bila true, PATCH /rest/v1/payments dijawab HTTP 500 (UPDATE gagal). */
  failUpdate: false,
  /** Semua INSERT yang berhasil dicatat (untuk menghitung event 'paid'). */
  inserts: [] as InsertRecord[],
  /** Semua URL fetch yang masuk (method + url), untuk assert guard PATCH. */
  requests: [] as string[],
  /** Nilai header Accept-Profile pada query storage.objects terakhir. */
  lastStorageAcceptProfile: null as string | null,
};

export function setupEnv(): void {
  Deno.env.set("SUPABASE_URL", SUPABASE_URL);
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "TEST_ONLY_FAKE_SERVICE_ROLE_KEY");
  Deno.env.set("SUPABASE_ANON_KEY", "TEST_ONLY_FAKE_ANON_KEY");
}

export function defaultPayment(overrides: Partial<MockPayment> = {}): MockPayment {
  return {
    id: PAYMENT_ID,
    booking_id: BOOKING_ID,
    method: "bank_transfer",
    gateway: "manual",
    status: "unpaid",
    amount: AMOUNT,
    proof_storage_path: PROOF_PATH,
    ...overrides,
  };
}

export function defaultBooking(overrides: Partial<MockBooking> = {}): MockBooking {
  return {
    id: BOOKING_ID,
    customer_id: CUSTOMER_ID,
    total_price: AMOUNT,
    booking_code: BOOKING_CODE,
    ...overrides,
  };
}

/** Reset state mock ke skenario default (happy path). */
export function resetStub(): void {
  stub.authUser = { id: ADMIN_ID, email: ADMIN_EMAIL };
  stub.profileRole = "admin";
  stub.payments = new Map([[PAYMENT_ID, defaultPayment()]]);
  stub.bookings = new Map([[BOOKING_ID, defaultBooking()]]);
  stub.objects = [{ bucket_id: "payment_proofs", name: PROOF_PATH, owner_id: CUSTOMER_ID }];
  stub.failInsert = null;
  stub.rpcError = null;
  stub.rpcTimeout = false;
  stub.rpcResult = null;
  stub.failUpdate = false;
  stub.inserts = [];
  stub.requests = [];
  stub.lastStorageAcceptProfile = null;
}

const origFetch = globalThis.fetch;

/** .single()/.maybeSingle() meminta Accept: application/vnd.pgrst.object+json;
    PostgREST sungguhan menjawab objek tunggal, atau 406 PGRST116 bila
    0/>1 baris. Stub harus meniru itu — bila stub mengembalikan array,
    postgrest-js TIDAK mengubahnya menjadi objek (role jadi undefined). */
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
      details:
        `Results contain ${rows.length} rows, application/vnd.pgrst.object+json requires 1 row`,
      hint: null,
    },
    406,
  );
}

function jsonRes(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

/** Ambil nilai filter PostgREST `col=eq.value` / `col=neq.value` / `col=in.(...)`. */
function param(url: URL, name: string): string | null {
  return url.searchParams.get(name);
}

function eqValue(url: URL, name: string): string | null {
  const v = param(url, name);
  if (v === null || !v.startsWith("eq.")) return null;
  return v.slice(3);
}

function neqValue(url: URL, name: string): string | null {
  const v = param(url, name);
  if (v === null || !v.startsWith("neq.")) return null;
  return v.slice(4);
}

function inValues(url: URL, name: string): string[] | null {
  const v = param(url, name);
  if (v === null || !v.startsWith("in.(") || !v.endsWith(")")) return null;
  return v.slice(4, -1).split(",").map((s) => s.trim()).filter(Boolean);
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

    if (!url.pathname.startsWith("/rest/v1/")) {
      throw new Error("fetch tak terduga dalam test: " + req.url);
    }
    // --- RPC verify_payment_proof (P2 — sakelar mode-gagal/override) ---
    // Rute ini aktif bila HANYA installFetchStub() yang dipasang (file
    // failure-modes). Bila installRpcStub() (P0) juga dipasang, wrapper
    // itu mencegat RPC lebih dulu dan rute ini tidak terjangkau — tidak
    // ada konflik. Tanpa sakelar, jawab {verified:true} (BUKAN emulasi
    // setia; emulasi ada di rpc_test_helpers.ts).
    if (url.pathname === "/rest/v1/rpc/verify_payment_proof" && method === "POST") {
      if (stub.rpcTimeout) {
        throw new Error("RPC timeout (stub)");
      }
      if (stub.rpcError) {
        return jsonRes(
          { message: stub.rpcError.message, code: stub.rpcError.code ?? "STUB_RPC_FAILED" },
          500,
        );
      }
      if (stub.rpcResult) {
        return jsonRes(stub.rpcResult);
      }
      return jsonRes({ verified: true });
    }
    const table = url.pathname.replace("/rest/v1/", "");

    // --- users: profil peran (getAuthedUser) ---
    if (table === "users" && method === "GET") {
      const id = eqValue(url, "id");
      if (stub.profileRole === null || id !== ADMIN_ID) {
        return singleResponse([], req);
      }
      return singleResponse([{ role: stub.profileRole }], req);
    }

    // --- payments ---
    if (table === "payments") {
      if (method === "GET") {
        // Anti-pakai-ulang: proof_storage_path=eq.X & id=neq.Y
        const path = eqValue(url, "proof_storage_path");
        if (path !== null) {
          const exclude = neqValue(url, "id");
          const rows = [...stub.payments.values()].filter(
            (p) => p.proof_storage_path === path && p.id !== exclude,
          );
          return jsonRes(rows);
        }
        const id = eqValue(url, "id");
        const row = id ? stub.payments.get(id) : undefined;
        return singleResponse(row ? [row] : [], req);
      }
      if (method === "PATCH") {
        // (P2) Sakelar UPDATE gagal: dijawab 500 sebelum logika guard
        // status, agar tes failure-modes dapat menguji CONFIRM_FAILED.
        if (stub.failUpdate) {
          return jsonRes(
            { message: "UPDATE gagal (stub)", code: "STUB_UPDATE_FAILED" },
            500,
          );
        }
        const id = eqValue(url, "id");
        const allowed = inValues(url, "status");
        const row = id ? stub.payments.get(id) : undefined;
        if (!row || (allowed && !allowed.includes(row.status))) {
          return singleResponse([], req);
        }
        // Body dibaca dulu (await), lalu status dicek ULANG dan state
        // ditulis dalam SATU segmen sinkron tanpa await di antaranya —
        // itulah yang membuat cek+tulis atomik di mock ini (meniru satu
        // statement UPDATE ... WHERE status IN (...) di PostgREST).
        // Tanpa cek ulang ini, dua PATCH bersamaan sama-sama membaca
        // status lama sebelum salah satunya menulis (bug mock, bukan
        // bug handler — ditemukan saat menjalankan tes konkurensi).
        const rawBody = typeof init?.body === "string"
          ? init.body
          : await req.text();
        const patch = JSON.parse(rawBody) as Partial<MockPayment>;
        const fresh = id ? stub.payments.get(id) : undefined;
        if (!fresh || (allowed && !allowed.includes(fresh.status))) {
          return singleResponse([], req);
        }
        const updated: MockPayment = { ...fresh, ...patch };
        stub.payments.set(fresh.id, updated);
        return singleResponse([updated], req);
      }
    }

    // --- bookings ---
    if (table === "bookings" && method === "GET") {
      const id = eqValue(url, "id");
      const row = id ? stub.bookings.get(id) : undefined;
      return singleResponse(row ? [row] : [], req);
    }

    // --- storage.objects (skema storage; Accept-Profile: storage) ---
    if (table === "objects" && method === "GET") {
      stub.lastStorageAcceptProfile =
        req.headers.get("Accept-Profile") ??
        req.headers.get("accept-profile");
      const bucket = eqValue(url, "bucket_id");
      const name = eqValue(url, "name");
      const rows = stub.objects.filter(
        (o) => o.bucket_id === bucket && o.name === name,
      );
      return singleResponse(rows, req);
    }

    // --- INSERT: payment_events / admin_activity_logs / notifications ---
    if (
      (table === "payment_events" ||
        table === "admin_activity_logs" ||
        table === "notifications") && method === "POST"
    ) {
      if (stub.failInsert === table) {
        return jsonRes(
          { message: "insert gagal (stub)", code: "STUB_INSERT_FAILED" },
          500,
        );
      }
      const body = JSON.parse(await req.text()) as unknown;
      const rows = Array.isArray(body) ? body : [body];
      for (const r of rows) stub.inserts.push({ table, row: r });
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

export function confirmRequest(
  body: unknown,
  opts: { token?: string | null } = {},
): Request {
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
  };
  const token = opts.token === undefined ? fakeJwt(ADMIN_ID) : opts.token;
  if (token) headers["Authorization"] = `Bearer ${token}`;
  return new Request(
    `${SUPABASE_URL}/functions/v1/confirm-manual-payment`,
    { method: "POST", headers, body: JSON.stringify(body) },
  );
}

export async function callConfirm(
  body: unknown,
  opts: { token?: string | null } = {},
): Promise<{ status: number; body: Record<string, unknown> }> {
  const res = await handleConfirmManualPayment(confirmRequest(body, opts));
  const text = await res.text();
  let parsed: Record<string, unknown>;
  try {
    parsed = JSON.parse(text) as Record<string, unknown>;
  } catch {
    parsed = { _raw: text };
  }
  return { status: res.status, body: parsed };
}

/** Panggil handler dengan body MENTAH (tidak di-JSON.stringify) — untuk
    menguji JSON tidak valid (P2). */
export async function callConfirmRaw(
  rawBody: string,
  opts: { token?: string | null } = {},
): Promise<{ status: number; body: Record<string, unknown> }> {
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
  };
  const token = opts.token === undefined ? fakeJwt(ADMIN_ID) : opts.token;
  if (token) headers["Authorization"] = `Bearer ${token}`;
  const res = await handleConfirmManualPayment(
    new Request(`${SUPABASE_URL}/functions/v1/confirm-manual-payment`, {
      method: "POST",
      headers,
      body: rawBody,
    }),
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
    kembalikan env seperti semula — untuk menguji SERVER_MISCONFIGURED
    (P2). Tanpa service key, serviceClient() melempar "belum diatur". */
export async function runWithoutServiceKey<T>(fn: () => Promise<T>): Promise<T> {
  Deno.env.delete("SUPABASE_SERVICE_ROLE_KEY");
  try {
    return await fn();
  } finally {
    setupEnv();
  }
}

export function countInserts(table: string): number {
  return stub.inserts.filter((i) => i.table === table).length;
}
