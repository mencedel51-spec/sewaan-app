// SEWAAN — Validasi murni untuk tile-proxy (tanpa import Deno).
// Dipakai tile-proxy/index.ts dan diuji langsung di Node.
// Aturan "bukan open proxy": upstream hardcode ke basemaps.cartocdn.com;
// TIDAK ADA parameter host/path/URL dari pemanggil yang diteruskan.
// Yang diterima hanya: style allowlist, z 0-20, x/y dalam 0..2^z-1,
// suffix .png atau @2x.png, dan query ?t=<token> saja.

export const TILE_STYLES = ["voyager", "light_all", "dark_all"] as const;
export type TileStyle = (typeof TILE_STYLES)[number];
export const TILE_DEFAULT_STYLE: TileStyle = "voyager";
export const TILE_MAX_ZOOM = 20;

export type TileRequest = {
  style: TileStyle;
  z: number;
  x: number;
  y: number;
  retina: boolean;
};

export type TileParse =
  | { ok: true; value: TileRequest }
  | { ok: false; error: string };

/**
 * Parse path URL tile. Format yang diterima:
 *   /tile-proxy/voyager/{z}/{x}/{y}.png
 *   /tile-proxy/{z}/{x}/{y}.png            (style default: voyager)
 *   Retina: {y}@2x.png
 * Segala bentuk lain (host/URL absolut, traversal ../, style tidak
 * dikenal, z/x/y di luar rentang, suffix lain) ditolak 400.
 * Catatan: new URL() sudah menormalkan "../" sebelum sampai ke sini;
 * regex ketat di bawah tetap menolak apa pun yang bukan angka/.png.
 */
export function parseTilePath(pathname: string): TileParse {
  const segments = pathname.split("/").filter(Boolean);
  const idx = segments.indexOf("tile-proxy");
  // "tile-proxy" WAJIB ada di path: tanpa itu, request bukan ke fungsi
  // ini. JANGAN pakai fallback slice(-4) — path hasil normalisasi URL
  // (mis. traversal "/tile-proxy/../voyager/..." menjadi
  // "/voyager/...") harus ditolak, bukan diterima sebagai tile valid.
  if (idx < 0) {
    return { ok: false, error: "Format URL tile tidak valid" };
  }
  const rest = segments.slice(idx + 1);
  if (rest.length !== 3 && rest.length !== 4) {
    return { ok: false, error: "Format URL tile tidak valid" };
  }

  let style: TileStyle = TILE_DEFAULT_STYLE;
  let zSeg: string;
  let xSeg: string;
  let ySeg: string;
  if (rest.length === 4) {
    const [styleSeg, z, x, y] = rest;
    if (!(TILE_STYLES as readonly string[]).includes(styleSeg)) {
      return { ok: false, error: "Style tile tidak diizinkan" };
    }
    style = styleSeg as TileStyle;
    [zSeg, xSeg, ySeg] = [z, x, y];
  } else {
    [zSeg, xSeg, ySeg] = rest;
  }

  if (!/^\d+$/.test(zSeg) || !/^\d+$/.test(xSeg)) {
    return { ok: false, error: "Parameter z/x tidak valid" };
  }
  const yMatch = /^(\d+)(@2x)?\.png$/.exec(ySeg);
  if (!yMatch) {
    return { ok: false, error: "Parameter y tidak valid" };
  }
  const z = Number(zSeg);
  const x = Number(xSeg);
  const y = Number(yMatch[1]);
  const retina = yMatch[2] === "@2x";
  if (!Number.isInteger(z) || z < 0 || z > TILE_MAX_ZOOM) {
    return { ok: false, error: "Zoom z harus 0-20" };
  }
  const maxCoord = 2 ** z - 1;
  if (
    !Number.isInteger(x) || x < 0 || x > maxCoord ||
    !Number.isInteger(y) || y < 0 || y > maxCoord
  ) {
    return { ok: false, error: "Koordinat x/y di luar rentang zoom" };
  }
  return { ok: true, value: { style, z, x, y, retina } };
}

/**
 * Periksa query string: HANYA parameter ?t=<token> yang dibaca.
 * Parameter lain ditolak (tidak ada passthrough query ke upstream).
 * Mengembalikan token (string kosong bila tidak ada).
 */
export function parseTileQuery(
  searchParams: URLSearchParams,
): { ok: true; token: string } | { ok: false; error: string } {
  for (const key of searchParams.keys()) {
    if (key !== "t") {
      return { ok: false, error: "Parameter query tidak diizinkan" };
    }
  }
  return { ok: true, token: searchParams.get("t") ?? "" };
}

/** Samarkan IP untuk log: IPv4 -> a.b.*.* ; IPv6 -> 3 grup pertama + ****. */
export function maskIp(ip: string): string {
  if (ip.includes(":")) {
    const parts = ip.split(":");
    return parts.slice(0, 3).join(":") + ":****:****:****:****:****";
  }
  const parts = ip.split(".");
  if (parts.length === 4) return `${parts[0]}.${parts[1]}.*.*`;
  return "unknown";
}

/**
 * Ambil IP klien dari x-forwarded-for.
 *
 * Dipakai ENTRI TERAKHIR rantai (yang ditambahkan proxy tepercaya
 * terdekat, yaitu edge Supabase) — bukan entri pertama, karena entri
 * pertama dapat dipalsukan client dengan mengirim header X-Forwarded-For
 * palsu sebelum request sampai ke edge.
 *
 * KEJUJURAN BATASAN: IP dari header BUKAN identitas tepercaya. Di balik
 * NAT/CGNAT banyak pengguna berbagi satu IP publik, dan rantai proxy di
 * hulu edge berada di luar kendali fungsi ini. Karena itu IP binding
 * di token dan rate limit adalah LAPISAN DEFENSE-IN-DEPTH (mempersulit
 * pencurian token + membatasi banjir per IP), BUKAN identitas pengguna.
 * Perlindungan utama tetap: secret HMAC server-side + masa berlaku token
 * 10 menit + rate limit + rotasi kunci bila terekspos. Di aplikasi penuh,
 * tile-token WAJIB memakai verify-jwt Supabase Auth.
 */
export function clientIp(req: Request): string {
  const forwarded = req.headers.get("x-forwarded-for");
  if (forwarded) {
    const parts = forwarded.split(",").map((s) => s.trim()).filter(Boolean);
    if (parts.length > 0) return parts[parts.length - 1];
  }
  return "unknown";
}
