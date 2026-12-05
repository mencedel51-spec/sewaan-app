// SEWAAN — Konfigurasi peta Rp0: OpenStreetMap + flutter_map.
// Aturan tile OSM (Zero Budget Policy §3) — JANGAN dilanggar:
//  - Atribusi "© OpenStreetMap contributors" SELALU terlihat.
//  - User-Agent valid yang mengidentifikasi SEWAAN.
//  - Cache tile min 7 hari; jangan bulk download / scrape.
//  - Tile OSM langsung AMAN untuk pengembangan + uji coba terbatas.
//    Peluncuran publik besar butuh izin/penyedia tile lain (Phase 10).
// Google Maps BELUM AKTIF (butuh billing) — tidak ada kode Google Maps
// di proyek ini. Bila nanti diaktifkan, ganti provider di file ini saja.
import '../../app/constants.dart';

class SewaanMapConfig {
  static const tileUrl = SewaanConstants.osmTileUrl;
  static const attribution = SewaanConstants.osmAttribution;
  static const userAgent = SewaanConstants.osmUserAgent;
  static const initialZoom = 13.0;
  static const minZoom = 5.0;
  static const maxZoom = 19.0;
}
