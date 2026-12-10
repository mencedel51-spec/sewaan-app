/// Formats an integer amount of rupiah, e.g. 150000 -> "Rp 150.000".
/// Written by hand (no locale data needed) so it works offline.
String formatRupiah(int amount) {
  final negative = amount < 0;
  final digits = amount.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write('.');
    buffer.write(digits[i]);
  }
  return '${negative ? '-Rp ' : 'Rp '}$buffer';
}
