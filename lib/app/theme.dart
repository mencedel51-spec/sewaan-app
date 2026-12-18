// SEWAAN — Design token (lengkap, mengikat)
// Brand (Phase 1 §0 + logo final 5 Des 2026):
//   Emerald #006B4F, Mint #20BD91, Deep Charcoal #172A35, putih.
// Logo final: huruf S gradasi Emerald -> Mint, kepala cewek di ujung atas,
// kepala cowok di ujung bawah. JANGAN ubah bentuk S atau posisi kepala.
// Token ini dipakai SEMUA layar — jangan hardcode warna di halaman.
import 'package:flutter/material.dart';

class SewaanColors {
  static const emerald = Color(0xFF006B4F);
  static const emeraldDark = Color(0xFF004D3A);
  static const mint = Color(0xFF20BD91);
  static const mintLight = Color(0xFFE6F7F1);
  static const charcoal = Color(0xFF172A35);
  static const charcoalSoft = Color(0xFF3D5261);
  static const background = Color(0xFFF7F8F7);
  static const surface = Colors.white;
  // Border cukup terlihat di kedua mode (non-teks >= 3:1):
  // terang 3,57:1 di putih; gelap 3,69:1 di surface gelap.
  static const border = Color(0xFF7C8B83);
  static const borderDark = Color(0xFF6B8799);
  static const danger = Color(0xFFC0392B);
  // Danger mode gelap lebih terang: 5,22:1 di surface gelap
  // (danger biasa hanya 2,57:1 di sana).
  static const dangerDark = Color(0xFFEF7D72);
  static const warning = Color(0xFFB7791F);
  static const success = Color(0xFF006B4F);

  // Text and icons placed on a LIGHT card or banner (cream, pale green,
  // pale pink, pale mint). The app follows ThemeMode.system, so the theme
  // default text is white in dark mode and invisible on these light
  // backgrounds. Always use these colours on light surfaces.
  static const onLight = Color(0xFF172A35);
  static const onLightSoft = Color(0xFF3D5261);
  static const pendingOnLight = Color(0xFF7A4E0F);

  // Status booking -> warna chip (SELALU disertai teks, jangan hanya
  // warna). Chip = teks warna status di latar warna sama 12% di atas
  // surface. Nilai per brightness dihitung lolos kontras >= 4,5:1 di
  // kedua mode (audit fondasi 18 Des 2026: sebelumnya chip gelap
  // 1,99-3,35:1). Pemanggil WAJIB meneruskan brightness tema:
  //   final chip = SewaanColors.statusChipColors(
  //     status, Theme.of(context).brightness);
  //   Container(color: chip.background,
  //     child: Text(label, style: TextStyle(color: chip.foreground)))
  static const statusPending = Color(0xFF7A4E0F);
  static const statusAccepted = Color(0xFF006B4F);
  static const statusOnTheWay = Color(0xFF1F6391);
  static const statusInProgress = Color(0xFF1F6391);
  static const statusCompleted = Color(0xFF006B4F);
  static const statusCancelled = Color(0xFF5A5A5A);
  static const statusDisputed = Color(0xFFA93226);
  static const statusRejected = Color(0xFF5A5A5A);

  static const statusPendingDark = Color(0xFFF2C14E);
  static const statusAcceptedDark = Color(0xFF20BD91);
  static const statusOnTheWayDark = Color(0xFF7FC4E8);
  static const statusInProgressDark = Color(0xFF7FC4E8);
  static const statusCompletedDark = Color(0xFF20BD91);
  static const statusCancelledDark = Color(0xFFC9D1D6);
  static const statusDisputedDark = Color(0xFFF1948A);
  static const statusRejectedDark = Color(0xFFC9D1D6);
  static const statusDefaultDark = Color(0xFFB9C8C0);

  /// Warna teks chip status untuk [brightness] tema saat ini.
  /// Default terang agar pemanggil lama tetap kompilasi — pemanggil
  /// baru harus meneruskan `Theme.of(context).brightness`, kalau
  /// tidak chip mode gelap kembali tidak terbaca.
  static Color forBookingStatus(
    String status, {
    Brightness brightness = Brightness.light,
  }) {
    if (brightness == Brightness.dark) {
      return switch (status) {
        'pending' => statusPendingDark,
        'accepted' => statusAcceptedDark,
        'on_the_way' => statusOnTheWayDark,
        'in_progress' => statusInProgressDark,
        'completed' => statusCompletedDark,
        'cancelled' => statusCancelledDark,
        'disputed' => statusDisputedDark,
        'rejected' => statusRejectedDark,
        _ => statusDefaultDark,
      };
    }
    return switch (status) {
      'pending' => statusPending,
      'accepted' => statusAccepted,
      'on_the_way' => statusOnTheWay,
      'in_progress' => statusInProgress,
      'completed' => statusCompleted,
      'cancelled' => statusCancelled,
      'disputed' => statusDisputed,
      'rejected' => statusRejected,
      _ => charcoalSoft,
    };
  }

  /// Pasangan warna chip status siap pakai: [foreground] teks dan
  /// [background] latar (warna teks 12% — pola chip yang sudah
  /// dipakai detail pesanan). Kontras pasangan ini >= 4,5:1 di
  /// surface terang maupun gelap.
  static ({Color foreground, Color background}) statusChipColors(
    String status,
    Brightness brightness,
  ) {
    final foreground = forBookingStatus(status, brightness: brightness);
    return (
      foreground: foreground,
      background: foreground.withValues(alpha: 0.12),
    );
  }
}

class SewaanSizes {
  // Tombol besar untuk pengguna awam (Phase 1 §10): tinggi min 56.
  static const buttonHeight = 56.0;
  static const buttonRadius = 14.0;
  static const cardRadius = 16.0;
  static const paddingPage = 20.0;
  static const paddingCard = 16.0;
  static const iconSize = 28.0;
}

class SewaanTheme {
  static ThemeData get light {
    const textTheme = TextTheme(
      // Judul halaman: besar, tegas, mudah dibaca.
      headlineMedium: TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.bold,
        color: SewaanColors.charcoal,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.bold,
        color: SewaanColors.charcoal,
      ),
      titleMedium: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: SewaanColors.charcoal,
      ),
      bodyLarge: TextStyle(
        fontSize: 17,
        height: 1.5,
        color: SewaanColors.charcoal,
      ),
      bodyMedium: TextStyle(
        fontSize: 16,
        height: 1.5,
        color: SewaanColors.charcoal,
      ),
      labelLarge: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.bold,
        color: Colors.white,
      ),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: const ColorScheme.light(
        primary: SewaanColors.emerald,
        // Mint terang: teks di atasnya charcoal (6,17:1), bukan
        // putih (2,40:1).
        secondary: SewaanColors.mint,
        onSecondary: SewaanColors.charcoal,
        surface: SewaanColors.surface,
        error: SewaanColors.danger,
        onError: Colors.white,
        onPrimary: Colors.white,
        onSurface: SewaanColors.charcoal,
      ),
      scaffoldBackgroundColor: SewaanColors.background,
      textTheme: textTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: SewaanColors.emerald,
        foregroundColor: Colors.white,
        centerTitle: false,
        titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: SewaanColors.emerald,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, SewaanSizes.buttonHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          ),
          textStyle: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: SewaanColors.emerald,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, SewaanSizes.buttonHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          ),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, SewaanSizes.buttonHeight),
          side: const BorderSide(color: SewaanColors.emerald, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          ),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          borderSide: const BorderSide(color: SewaanColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          borderSide: const BorderSide(color: SewaanColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          borderSide: const BorderSide(color: SewaanColors.emerald, width: 2),
        ),
      ),
      cardTheme: CardThemeData(
        color: SewaanColors.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SewaanSizes.cardRadius),
          side: const BorderSide(color: SewaanColors.border),
        ),
      ),
    );
  }

  static ThemeData get dark {
    const textTheme = TextTheme(
      headlineMedium: TextStyle(
        fontSize: 26,
        fontWeight: FontWeight.bold,
        color: Colors.white,
      ),
      titleLarge: TextStyle(
        fontSize: 20,
        fontWeight: FontWeight.bold,
        color: Colors.white,
      ),
      titleMedium: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        color: Colors.white,
      ),
      bodyLarge: TextStyle(fontSize: 17, height: 1.5, color: Color(0xFFE8EDEA)),
      bodyMedium: TextStyle(
        fontSize: 16,
        height: 1.5,
        color: Color(0xFFE8EDEA),
      ),
      labelLarge: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.bold,
        color: Colors.white,
      ),
    );
    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: const ColorScheme.dark(
        primary: SewaanColors.mint,
        secondary: SewaanColors.mint,
        onSecondary: Color(0xFF122019),
        surface: Color(0xFF1E2E38),
        // Error gelap memakai dangerDark agar terbaca di surface
        // gelap; teks di atasnya charcoal.
        error: SewaanColors.dangerDark,
        onError: SewaanColors.charcoal,
        onPrimary: Color(0xFF122019),
        onSurface: Colors.white,
      ),
      scaffoldBackgroundColor: const Color(0xFF122019),
      textTheme: textTheme,
      appBarTheme: const AppBarTheme(
        backgroundColor: SewaanColors.emerald,
        foregroundColor: Colors.white,
        centerTitle: false,
        titleTextStyle: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: SewaanColors.emerald,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, SewaanSizes.buttonHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          ),
          textStyle: const TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: SewaanColors.emerald,
          foregroundColor: Colors.white,
          minimumSize: const Size(0, SewaanSizes.buttonHeight),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          ),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, SewaanSizes.buttonHeight),
          foregroundColor: SewaanColors.mint,
          side: const BorderSide(color: SewaanColors.mint, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          ),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFF1E2E38),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        labelStyle: const TextStyle(color: Color(0xFFB9C8C0)),
        hintStyle: const TextStyle(color: Color(0xFF9DB3A8)),
        floatingLabelStyle: const TextStyle(color: SewaanColors.mint),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          borderSide: const BorderSide(color: SewaanColors.borderDark),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          borderSide: const BorderSide(color: SewaanColors.borderDark),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          borderSide: const BorderSide(color: SewaanColors.mint, width: 2),
        ),
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF1E2E38),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SewaanSizes.cardRadius),
          side: const BorderSide(color: SewaanColors.borderDark),
        ),
      ),
    );
  }
}
