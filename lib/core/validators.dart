// SEWAAN — Validasi input (Bahasa Indonesia, pesan sederhana).
class SewaanValidators {
  static String? fullName(String? value) {
    if (value == null || value.trim().length < 3) {
      return 'Nama lengkap minimal 3 huruf.';
    }
    return null;
  }

  static String? email(String? value) {
    if (value == null || !value.contains('@') || !value.contains('.')) {
      return 'Tulis alamat email yang benar, contoh: nama@email.com.';
    }
    return null;
  }

  static String? password(String? value) {
    if (value == null || value.length < 8) {
      return 'Kata sandi minimal 8 karakter.';
    }
    return null;
  }

  /// Normalisasi nomor HP Indonesia ke format +62xxxxxxxxx yang
  /// diterima database (constraint phone_format). Menerima
  /// 08..., 62..., +62..., dengan spasi/strip/titik. Mengembalikan
  /// null bila nomor tidak valid. SATU helper untuk semua jalur
  /// (daftar, profil, checkout) agar nomor format 08 tidak hilang
  /// diam-diam seperti riwayat build 54-65.
  static String? normalizePhone(String? value) {
    if (value == null) return null;
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    final normalized = digits.startsWith('62')
        ? digits
        : digits.startsWith('0')
        ? '62${digits.substring(1)}'
        : digits;
    if (!RegExp(r'^62[0-9]{8,13}$').hasMatch(normalized)) return null;
    return '+$normalized';
  }

  /// Samarkan nomor HP untuk tampilan profil: hanya awalan negara
  /// dan 4 digit terakhir yang terlihat, misalnya +62••••••1808.
  static String maskPhone(String? value) {
    final normalized = normalizePhone(value);
    if (normalized == null) return '••••••••';
    final last4 = normalized.substring(normalized.length - 4);
    return '+62••••••$last4';
  }

  /// Nomor HP Indonesia: 08xxxxxxxxxx atau +62xxxxxxxxx.
  static String? phone(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Tulis nomor HP Anda.';
    }
    if (normalizePhone(value) == null) {
      return 'Tulis nomor HP yang benar, contoh: 081234567890.';
    }
    return null;
  }

  static String? notEmpty(String? value, String fieldName) {
    if (value == null || value.trim().isEmpty) {
      return '$fieldName wajib diisi.';
    }
    return null;
  }

  static String? amount(String? value) {
    final amount = int.tryParse((value ?? '').replaceAll('.', ''));
    if (amount == null || amount <= 0) {
      return 'Tulis jumlah yang benar (angka, lebih dari 0).';
    }
    return null;
  }
}
