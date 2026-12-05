// SEWAAN — Pesan error Bahasa Indonesia yang bisa diperbaiki pengguna.
// Aturan (Phase 1 §10): jangan tampilkan kode error mentah. Jelaskan
// apa yang terjadi + apa yang harus dilakukan pengguna.
class SewaanErrorMessages {
  static String from(dynamic error) {
    final text = error.toString();
    if (text.contains('transisi ilegal') || text.contains('TRANSISI_ILEGAL')) {
      return 'Aksi ini tidak bisa dilakukan untuk pesanan ini. '
          'Muat ulang halaman untuk melihat status terbaru.';
    }
    if (text.contains('Failed host lookup') ||
        text.contains('SocketException') ||
        text.contains('Network is unreachable')) {
      return 'Koneksi internet terputus. Periksa internet Anda, lalu tekan Coba Lagi.';
    }
    if (text.contains('Invalid login credentials')) {
      return 'Email atau kata sandi salah. Periksa kembali, atau tekan "Lupa kata sandi".';
    }
    if (text.contains('User already registered')) {
      return 'Email ini sudah terdaftar. Silakan masuk, atau atur ulang kata sandi.';
    }
    if (text.contains('Password should be')) {
      return 'Kata sandi minimal 8 karakter. Buat kata sandi yang lebih panjang.';
    }
    if (text.contains('SIMULASI')) {
      return text; // Pesan simulasi sudah jelas — teruskan apa adanya.
    }
    return 'Terjadi kesalahan. Coba lagi sebentar lagi. Bila terus gagal, hubungi bantuan.';
  }
}
