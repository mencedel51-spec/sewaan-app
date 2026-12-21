// SEWAAN — Mode layanan per layanan (perintah Riki 21 Des 2026).
//
// Dulu checkout menampilkan tiga mode yang sama untuk SEMUA
// layanan, termasuk "Online (Zoom/Meet)" dan "Di rumah
// mitra/guru" untuk Urut/Pijit — tidak masuk akal. Sekarang:
// - Layanan pendidikan (Les Privat, Guru Ngaji, Bimbel): di rumah
//   pelanggan, di rumah mitra/guru, atau Online (Zoom/Meet).
// - Layanan fisik lain (termasuk Urut/Pijit): di rumah pelanggan
//   atau di rumah mitra. Tanpa Online, tanpa label guru.

const workModeCustomerHome = 'Di rumah pelanggan';
const workModePartnerHome = 'Di rumah mitra';
const workModeTeacherHome = 'Di rumah mitra/guru';
const workModeOnline = 'Online (Zoom/Meet)';

/// Layanan pendidikan yang boleh Online (Zoom/Meet).
bool isEducationService({String? slug, String? name}) {
  final s = (slug ?? '').toLowerCase();
  final n = (name ?? '').toLowerCase();
  return s.contains('les-privat') ||
      s.contains('guru-ngaji') ||
      s.contains('mengaji') ||
      s.contains('bimbel') ||
      n.contains('les privat') ||
      n.contains('guru ngaji') ||
      n.contains('mengaji') ||
      n.contains('bimbel');
}

/// Mode yang sah untuk satu layanan, urutan tampil di checkout.
List<String> workModesForService({String? slug, String? name}) {
  if (isEducationService(slug: slug, name: name)) {
    return const [workModeCustomerHome, workModeTeacherHome, workModeOnline];
  }
  return const [workModeCustomerHome, workModePartnerHome];
}
