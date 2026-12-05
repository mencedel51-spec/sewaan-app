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

  /// Nomor HP Indonesia: 08xxxxxxxxxx atau +62xxxxxxxxx.
  static String? phone(String? value) {
    if (value == null) return 'Tulis nomor HP Anda.';
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    final normalized = digits.startsWith('62')
        ? digits
        : digits.startsWith('0')
            ? '62${digits.substring(1)}'
            : digits;
    if (!RegExp(r'^62[0-9]{8,13}$').hasMatch(normalized)) {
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
