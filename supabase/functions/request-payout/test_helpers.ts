// Helper + mock Supabase (fetch stub) untuk Deno.test request-payout.
// BUKAN file test (tidak bernama *_test.ts).
// Semua secret di sini adalah nilai PALSU yang jelas-jelas hanya untuk
// pengujian lokal ("TEST_ONLY_FAKE_..."), BUKAN kredensial asli.
//
// CARA KERJA MOCK (pola yang sama seperti
// confirm-manual-payment/test_helpers.ts): supabase-js berkomunikasi lewat
// fetch (PostgREST + GoTrue), jadi stub mengganti globalThis.fetch dan
// menjawab sesuai state mock di bawah. TIDAK ADA jaringan nyata dan TIDAK
// ADA Edge Function sungguhan yang dijalankan dalam test ini. Dijalankan:
//   deno test --allow-all supabase/functions/request-payout/
//
// CAKUPAN MOCK: GoTrue /auth/v1/user, users (peran), commissions (GET
// single + PATCH payout_status), payments (GET: cek payment 'paid' untuk
// booking — E-H1), partner_payout_accounts (GET maybeSingle), Xendit
// Sandbox POST /v2/disbursements (dijawab stub, bukan jaringan nyata),
// admin_activity_logs (POST dicatat). Yang TIDAK diemulasi: validasi
// JWT sungguhan, perilaku PostgREST/Cloud di luar rute di atas.
//
// BATASAN: stub ini membuktikan handler mengirim query yang benar dan
// bereaksi benar atas hasilnya. Ini BUKAN bukti perilaku Cloud.

import { handleRequestPayout } from "./index.ts";

export const SUPABASE_URL = "https://test.supabase.co";
export const ADMIN_ID = "admin-1";
export const ADMIN_EMAIL = "admin@test.local";
export const PARTNER_ID = "partner-1";
export const BOOKING_ID = "book-1";
export const COMMISSION_ID = "com-1";
export const COMMISSION_AMOUNT = 100000;
export const PARTNER_AMOUNT = 90000;

export type MockCommission = {
  id: string;
  booking_id: string;
  partner_id: string;
  partner_amount: number;
  payout_status: string;
};

export type MockPayment = {
  id: string;
  booking_id: string;
  status: string;
};

export type MockAccount = {
  bank_code: string;
  account_number: string;
  account_holder_name: string;
  is_verified: boolean;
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
  commissions: new Map<string, MockCommission>(),
  /** Payment untuk booking komisi (dipakai cek E-H1). */
  payments: [] as MockPayment[],
  /** null -> mitra belum mengatur rekening (422 NO_PAYOUT_ACCOUNT). */
  account: {
    bank_code: "BCA",
    account_number: "1234567890",
    account_holder_name: "Mitra Uji",
    is_verified: true,
  } as MockAccount | null,
  /** Bila true, GET /rest/v1/payments (cek E-H1) dijawab HTTP 500. */
  failPaymentsCheck: false,
  /** Semua INSERT yang berhasil dicatat. */
  inserts: [] as InsertRecord[],
  /** Semua URL fetch yang masuk (method + url), untuk assert. */
  requests: [] as string[],
};

export function setupEnv(): void {
  Deno.env.set("SUPABASE_URL", SUPABASE_URL);
  Deno.env.set("SUPABASE_SERVICE_ROLE_KEY", "TEST_ONLY_FAKE_SERVICE_ROLE_KEY");
  Deno.env.set("SUPABASE_ANON_KEY", "TEST_ONLY_FAKE_ANON_KEY");
  Deno.env.set("XENDIT_API_KEY", "xnd_development_TEST_ONLY_FAKE_KEY");
}

export function defaultCommission(
  overrides: Partial<MockCommission> = {},
): MockCommission {
  return {
    id: COMMISSION_ID,
    booking_id: BOOKING_ID,
    partner_id: PARTNER_ID,
    partner_amount: PARTNER_AMOUNT,
    payout_status: "pending",
    ...overrides,
  };
}

/** Reset state mock ke skenario default: komisi pending + payment paid ada. */
export function resetStub(): void {
  stub.authUser = { id: ADMIN_ID, email: ADMIN_EMAIL };
  stub.profileRole = "admin";
  stub.commissions = new Map([[COMMISSION_ID, defaultCommission()]]);
  stub.payments = [{ id: "pay-1", booking_id: BOOKING_ID, status: "paid" }];
  stub.account = {
    bank_code: "BCA",
    account_number: "1234567890",
    account_holder_name: "Mitra Uji",
    is_verified: true,
  };
  stub.failPaymentsCheck = false;
  stub.inserts = [];
  stub.requests = [];
}

const origFetch = globalThis.fetch;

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

function eqValue(url: URL, name: string): string | null {
  const v = url.searchParams.get(name);
  if (v === null || !v.startsWith("eq.")) return null;
  return v.slice(3);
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

    // --- Xendit Sandbox: POST /v2/disbursements (SIMULASI, stub) ---
    if (url.host === "api.xendit.co" && url.pathname === "/v2/disbursements") {
      if (method !== "POST") return jsonRes({ message: "method salah" }, 405);
      return jsonRes({ id: "disb-test-1", reference_id: `payout:${COMMISSION_ID}` });
    }

    if (!url.pathname.startsWith("/rest/v1/")) {
      throw new Error("fetch tak terduga dalam test: " + req.url);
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

    // --- commissions: GET single + PATCH payout_status ---
    if (table === "commissions") {
      if (method === "GET") {
        const id = eqValue(url, "id");
        const row = id ? stub.commissions.get(id) : undefined;
        return singleResponse(row ? [row] : [], req);
      }
      if (method === "PATCH") {
        const id = eqValue(url, "id");
        const row = id ? stub.commissions.get(id) : undefined;
        if (!row) return singleResponse([], req);
        const patch = JSON.parse(
          typeof init?.body === "string" ? init.body : await req.text(),
        ) as Partial<MockCommission>;
        const updated: MockCommission = { ...row, ...patch };
        stub.commissions.set(row.id, updated);
        return singleResponse([updated], req);
      }
    }

    // --- payments: GET cek E-H1 (booking_id=eq.X & status=eq.paid) ---
    if (table === "payments" && method === "GET") {
      if (stub.failPaymentsCheck) {
        return jsonRes(
          { message: "cek payment gagal (stub)", code: "STUB_PAYMENTS_FAILED" },
          500,
        );
      }
      const bookingId = eqValue(url, "booking_id");
      const status = eqValue(url, "status");
      const rows = stub.payments.filter(
        (p) =>
          (bookingId === null || p.booking_id === bookingId) &&
          (status === null || p.status === status),
      );
      return jsonRes(rows);
    }

    // --- partner_payout_accounts: GET maybeSingle (default account) ---
    if (table === "partner_payout_accounts" && method === "GET") {
      return singleResponse(stub.account ? [stub.account] : [], req);
    }

    // --- INSERT: admin_activity_logs ---
    if (table === "admin_activity_logs" && method === "POST") {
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

export function payoutRequest(
  body: unknown,
  opts: { token?: string | null } = {},
): Request {
  const headers: Record<string, string> = {
    "Content-Type": "application/json",
  };
  const token = opts.token === undefined ? fakeJwt(ADMIN_ID) : opts.token;
  if (token) headers["Authorization"] = `Bearer ${token}`;
  return new Request(
    `${SUPABASE_URL}/functions/v1/request-payout`,
    { method: "POST", headers, body: JSON.stringify(body) },
  );
}

export async function callPayout(
  body: unknown,
  opts: { token?: string | null } = {},
): Promise<{ status: number; body: Record<string, unknown> }> {
  const res = await handleRequestPayout(payoutRequest(body, opts));
  const text = await res.text();
  let parsed: Record<string, unknown>;
  try {
    parsed = JSON.parse(text) as Record<string, unknown>;
  } catch {
    parsed = { _raw: text };
  }
  return { status: res.status, body: parsed };
}
