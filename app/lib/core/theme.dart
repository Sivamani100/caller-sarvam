import 'package:flutter/material.dart';

class AppTheme {
  AppTheme._();

  // Typography (Matter-style geometric sans + Telugu script fallback)
  static const String fontFamily = 'PlusJakartaSans';
  static const List<String> fontFallback = ['Noto Sans Telugu', 'sans-serif'];

  // Obsidian Dark Surfaces
  static const Color seed = Color(0xFF0D9488);
  static const Color surfaceBg = Color(0xFF090D16); // Deep midnight obsidian
  static const Color cardSurface = Color(0xFF121826); // Rich charcoal card
  static const Color subtleSurface = Color(0xFF1B2436); // Elevated chip / track
  static const Color pillSelectedSurface = Color(0xFF25324B);
  static const Color navBarBg = Color(0xFF0E1420);
  static const Color borderLight = Color(0xFF232F46);

  // Dark Mode Ink Hierarchy
  static const Color ink = Color(0xFFF8FAFC);
  static const Color inkSecondary = Color(0xFFCBD5E1);
  static const Color inkMuted = Color(0xFF8B9BB4);

  // Luminous Semantic Color Indicators (Dark-Optimized)
  // Teal Brand / AI Aparna
  static const Color primaryTeal = Color(0xFF2DD4BF);
  static const Color btnTeal = Color(0xFF0D9488);
  static const Color tealBg = Color(0xFF0A282B);
  static const Color tealBorder = Color(0xFF134E4A);

  // Success / Verified / Active / Call Back
  static const Color successGreen = Color(0xFF34D399);
  static const Color btnGreen = Color(0xFF059669);
  static const Color successBg = Color(0xFF082A21);
  static const Color successBorder = Color(0xFF065F46);

  // Urgent / Failed / Error / Destructive
  static const Color urgentRed = Color(0xFFF87171);
  static const Color btnRed = Color(0xFFDC2626);
  static const Color urgentBg = Color(0xFF2B1218);
  static const Color urgentBorder = Color(0xFF7F1D1D);

  // Pending / Warning / Spam / Travel
  static const Color spamAmber = Color(0xFFFBBF24);
  static const Color btnAmber = Color(0xFFD97706);
  static const Color amberBg = Color(0xFF291E0B);
  static const Color amberBorder = Color(0xFF78350F);

  // Live Dialing / Outbound AI / Alarms / Info
  static const Color brandBlue = Color(0xFF60A5FA);
  static const Color btnBlue = Color(0xFF2563EB);
  static const Color brandBlueBg = Color(0xFF0D203C);
  static const Color brandBlueBorder = Color(0xFF1E40AF);

  // Contacts / Callbacks / Settings Category
  static const Color violet = Color(0xFFA78BFA);
  static const Color btnViolet = Color(0xFF7C3AED);
  static const Color violetBg = Color(0xFF1C1436);
  static const Color violetBorder = Color(0xFF5B21B6);

  static TextStyle _baseText(
    double size,
    FontWeight weight, {
    Color? color,
    double letterSpacing = 0,
    double? height,
  }) {
    return TextStyle(
      fontFamily: fontFamily,
      fontFamilyFallback: fontFallback,
      fontSize: size,
      fontWeight: weight,
      color: color ?? ink,
      letterSpacing: letterSpacing,
      height: height,
    );
  }

  static ThemeData light() => dark();

  static ThemeData dark() {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
      surface: surfaceBg,
      primary: primaryTeal,
      onPrimary: const Color(0xFF042F2E),
      secondary: brandBlue,
      tertiary: violet,
      error: urgentRed,
    );

    final textTheme = TextTheme(
      headlineSmall: _baseText(24, FontWeight.w800, letterSpacing: -0.5),
      titleLarge: _baseText(20, FontWeight.w800, letterSpacing: -0.4),
      titleMedium: _baseText(16.5, FontWeight.w700, letterSpacing: -0.2),
      titleSmall: _baseText(14, FontWeight.w700, letterSpacing: -0.1),
      bodyLarge: _baseText(15, FontWeight.w500, height: 1.45),
      bodyMedium: _baseText(
        13.5,
        FontWeight.w500,
        color: inkSecondary,
        height: 1.45,
      ),
      bodySmall: _baseText(12, FontWeight.w500, color: inkMuted),
      labelLarge: _baseText(14.5, FontWeight.w700),
      labelMedium: _baseText(12, FontWeight.w700),
      labelSmall: _baseText(11, FontWeight.w700),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      fontFamily: fontFamily,
      colorScheme: scheme,
      scaffoldBackgroundColor: surfaceBg,
      textTheme: textTheme,
      appBarTheme: AppBarTheme(
        backgroundColor: surfaceBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: 20,
        titleTextStyle: _baseText(21, FontWeight.w800, letterSpacing: -0.4),
        iconTheme: const IconThemeData(color: ink, size: 22),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: borderLight),
        ),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardSurface,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: _baseText(18, FontWeight.w800),
        contentTextStyle: _baseText(14, FontWeight.w500, color: inkSecondary),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: const BorderSide(color: borderLight),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: cardSurface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: const BorderSide(color: borderLight),
        ),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: cardSurface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
          side: const BorderSide(color: borderLight),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: pillSelectedSurface,
        contentTextStyle: _baseText(13.5, FontWeight.w600, color: ink),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: borderLight),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: subtleSurface,
        labelStyle: _baseText(13.5, FontWeight.w600, color: inkMuted),
        hintStyle: _baseText(
          13.5,
          FontWeight.w500,
          color: const Color(0xFF64748B),
        ),
        helperStyle: _baseText(12, FontWeight.w500, color: inkMuted),
        prefixIconColor: inkMuted,
        suffixIconColor: inkMuted,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: borderLight),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: borderLight),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: primaryTeal, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: urgentRed),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 15,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
          backgroundColor: btnTeal,
          foregroundColor: Colors.white,
          shape: const StadiumBorder(),
          elevation: 0,
          textStyle: _baseText(14.5, FontWeight.w700, color: Colors.white),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          side: const BorderSide(color: Color(0xFF2D3B55)),
          foregroundColor: ink,
          backgroundColor: subtleSurface,
          shape: const StadiumBorder(),
          textStyle: _baseText(14, FontWeight.w700, color: ink),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primaryTeal,
          shape: const StadiumBorder(),
          textStyle: _baseText(13.5, FontWeight.w700, color: primaryTeal),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: const BorderSide(color: borderLight),
        backgroundColor: subtleSurface,
        labelStyle: _baseText(12.5, FontWeight.w600, color: ink),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: navBarBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        height: 74,
        indicatorColor: tealBg,
        indicatorShape: const StadiumBorder(),
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return _baseText(
            12,
            selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? ink : inkMuted,
          );
        }),
      ),
      dividerTheme: const DividerThemeData(
        color: borderLight,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
