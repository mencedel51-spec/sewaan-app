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
    if (text.contains('PGRST205') ||
        text.contains('Could not find the table') ||
        text.contains('does not exist')) {
      return 'Database belum siap: tabel yang dibutuhkan belum ada di Supabase Cloud. Migrasi masih menunggu persetujuan pemilik.';
    }
    // 42501 (Phase 16/17): GRANT tabel belum diberikan — mis. halaman
    // "Kontrakan Saya" 11 Des 00:55 WIB. Jangan sembunyikan di balik
    // pesan generik: sebut penyebab + apa yang harus dilakukan.
    if (text.contains('42501') ||
        text.contains('permission denied for table') ||
        text.contains('insufficient_privilege')) {
      return 'Izin database belum diberikan (42501): tabel ini belum bisa '
          'diakses dari aplikasi. Perbaikan sudah disiapkan — minta admin '
          'mendorong migrasi terbaru, lalu coba lagi.';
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
        RegExp(r'^(Hanya|Foto|Status|Berat|Tugas|Upah|Pakaian|Pesanan|'
                r'Jenis|Mitra|Kurir|Aksi)')
            .hasMatch(serverMessage)) {
      return serverMessage;
    }
    if (text.contains('SIMULASI')) {
      return text; // Pesan simulasi sudah jelas — teruskan apa adanya.
    }
    return 'Terjadi kesalahan. Coba lagi sebentar lagi. Bila terus gagal, hubungi bantuan.';
  }
}
