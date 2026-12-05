// SEWAAN — Zero Budget guard untuk Xendit.
// SIMULASI SANDBOX SAJA. Mode produksi BELUM AKTIF.
//
// Aturan (Kebijakan Zero Budget 5 Des 2026):
//  - Xendit HANYA dipakai dengan key sandbox (diawali "xnd_development_").
//  - Bila key produksi terpasang (atau key bukan sandbox), SEMUA function
//    pembayaran MENOLAK dengan 503 — bukan diam-diam memproses uang nyata.
//  - Jangan pernah menyebut simulasi sebagai transaksi sungguhan.
export function assertSandboxXendit(): string {
  const key = Deno.env.get("XENDIT_API_KEY");
  if (!key) throw new Error("XENDIT_API_KEY belum diatur sebagai Secret");
  if (!key.startsWith("xnd_development_")) {
    throw new Error(
      "SIMULASI SAJA: key Xendit bukan sandbox (xnd_development_). " +
        "Mode produksi BELUM AKTIF — butuh akun + dokumen legal + persetujuan Riki.",
    );
  }
  return key;
}

export function xenditAuthHeader(key: string): string {
  // Xendit memakai HTTP Basic Auth: key sebagai username, password kosong.
  return "Basic " + btoa(`${key}:`);
}

export const XENDIT_BASE_URL = "https://api.xendit.co";

/** Label wajib di setiap respons pembayaran simulasi. */
export const SIMULATION_NOTICE =
  "SIMULASI — bukan transaksi sungguhan (Xendit Sandbox).";
