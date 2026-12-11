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
  static const border = Color(0xFFE2E8E5);
  static const danger = Color(0xFFC0392B);
  static const warning = Color(0xFFB7791F);
  static const success = Color(0xFF006B4F);

  // Text and icons placed on a LIGHT card or banner (cream, pale green,
  // pale pink, pale mint). The app follows ThemeMode.system, so the theme
  // default text is white in dark mode and invisible on these light
  // backgrounds. Always use these colours on light surfaces.
  static const onLight = Color(0xFF172A35);
  static const onLightSoft = Color(0xFF3D5261);
  static const pendingOnLight = Color(0xFF7A4E0F);

  // Status booking -> warna (SELALU disertai teks, jangan hanya warna).
  static const statusPending = Color(0xFFB7791F);
  static const statusAccepted = Color(0xFF006B4F);
  static const statusOnTheWay = Color(0xFF2471A3);
  static const statusInProgress = Color(0xFF2471A3);
  static const statusCompleted = Color(0xFF006B4F);
  static const statusCancelled = Color(0xFF7B7B7B);
  static const statusDisputed = Color(0xFFC0392B);
  static const statusRejected = Color(0xFF7B7B7B);

  static Color forBookingStatus(String status) {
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
        secondary: SewaanColors.mint,
        surface: SewaanColors.surface,
        error: SewaanColors.danger,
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
        surface: Color(0xFF1E2E38),
        error: SewaanColors.danger,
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
          borderSide: const BorderSide(color: Color(0xFF2E4250)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(SewaanSizes.buttonRadius),
          borderSide: const BorderSide(color: Color(0xFF2E4250)),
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
          side: const BorderSide(color: Color(0xFF2E4250)),
        ),
      ),
    );
  }
}
