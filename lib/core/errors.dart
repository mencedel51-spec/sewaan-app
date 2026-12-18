// SEWAAN — Pesan error Bahasa Indonesia yang bisa diperbaiki pengguna.
// Aturan (Phase 1 §10): jangan tampilkan kode error mentah. Jelaskan
// apa yang terjadi + apa yang harus dilakukan pengguna.
class SewaanErrorMessages {
  static String from(dynamic error) {
    final text = error.toString();
    // Sesi berakhir / token tidak berlaku: arahkan masuk ulang,
    // jangan pesan generik yang membuat warga mencoba berulang.
    if (text.contains('JWT expired') ||
        text.contains('jwt expired') ||
        text.contains('Invalid Refresh Token') ||
        text.contains('Refresh Token Not Found') ||
        text.contains('refresh_token_not_found') ||
        text.contains('session_not_found') ||
        text.contains('Auth session missing') ||
        text.contains('PGRST301')) {
      return 'Sesi Anda sudah berakhir. Silakan keluar lalu masuk '
          'lagi untuk melanjutkan.';
    }
    if (text.contains('sendiri') || text.contains('own_service') || text.contains('self_booking')) {
      return 'Anda tidak bisa memesan layanan Anda sendiri. Pilih mitra lain.';
    }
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
    if (text.contains('PGRST205') ||
        text.contains('Could not find the table') ||
        text.contains('does not exist')) {
      // Detail teknis (tabel/migrasi) hanya untuk log/admin,
      // tidak ditampilkan ke warga.
      return 'Layanan sedang diperbaiki. Coba lagi sebentar lagi; '
          'bila terus gagal, hubungi bantuan.';
    }
    // Izin akses server belum beres (42501 dsb): warga cukup tahu
    // layanannya sedang diperbaiki; kode teknis tidak ditampilkan.
    if (text.contains('42501') ||
        text.contains('permission denied for table') ||
        text.contains('insufficient_privilege') ||
        text.contains('row-level security')) {
      return 'Layanan sedang diperbaiki. Coba lagi sebentar lagi; '
          'bila terus gagal, hubungi bantuan.';
    }
    if (text.contains('23503') ||
        text.contains('violates foreign key') ||
        text.contains('_fkey')) {
      return 'Profil akun Anda belum lengkap. Silakan keluar lalu masuk lagi, '
          'kemudian coba lagi. Jika masih gagal, hubungi bantuan.';
    }
    if (text.contains('23505') ||
        text.contains('duplicate key') ||
        text.contains('reviews_booking_id_key')) {
      return 'Penilaian untuk pesanan ini sudah terkirim. Tidak perlu mengirim ulang.';
    }
    if (text.contains('23514') || text.contains('violates check constraint')) {
      return 'Pesanan ini sedang dibekukan atau datanya tidak memenuhi '
          'syarat. Muat ulang halaman; bila masih gagal, hubungi bantuan '
          'lewat Pengaduan.';
    }
    // Pesan server Bahasa Indonesia yang sudah jelas (RPC laundry,
    // pencocokan gender, konfirmasi tunai) diteruskan tanpa kode mentah.
    final messageMatch = RegExp(r'message: ([^,}]+)').firstMatch(text);
    final serverMessage = messageMatch?.group(1)?.trim();
    if (serverMessage != null &&
        RegExp(
          r'^(Hanya|Foto|Status|Berat|Tugas|Upah|Pakaian|Pesanan|'
          r'Jenis|Mitra|Kurir|Aksi|Tagihan|Saldo|Anda|Silakan|Alasan|Setoran)',
        ).hasMatch(serverMessage)) {
      return serverMessage;
    }
    if (text.contains('SIMULASI')) {
      return text; // Pesan simulasi sudah jelas — teruskan apa adanya.
    }
    return 'Terjadi kesalahan. Coba lagi sebentar lagi. Bila terus gagal, hubungi bantuan.';
  }
}
