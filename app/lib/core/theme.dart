import 'package:flutter/material.dart';

class AppTheme {
  AppTheme._();

  // Brand & Core Typography
  static const String fontFamily = 'PlusJakartaSans';
  static const List<String> fontFallback = ['Noto Sans Telugu', 'sans-serif'];

  // Brand Primary & Neutral Canvas
  static const Color seed = Color(0xFF0D9488); // Crisp Electric Teal
  static const Color primaryTeal = Color(0xFF0D9488);
  static const Color tealBg = Color(0xFFF0FDFA);
  static const Color tealBorder = Color(0xFF99F6E4);

  static const Color surfaceBg = Color(0xFFF4F7FB);
  static const Color subtleSurface = Color(0xFFEDF1F8);
  static const Color borderLight = Color(0xFFE4EAF3);
  static const Color ink = Color(0xFF0F172A);
  static const Color inkSecondary = Color(0xFF475569);
  static const Color inkMuted = Color(0xFF64748B);

  // Universal Semantic Color Indicators
  // Verified / Active / Completed / Call Back
  static const Color successGreen = Color(0xFF059669);
  static const Color successBg = Color(0xFFECFDF5);
  static const Color successBorder = Color(0xFFA7F3D0);

  // Urgent / Failed / Error / Destructive
  static const Color urgentRed = Color(0xFFDC2626);
  static const Color urgentBg = Color(0xFFFEF2F2);
  static const Color urgentBorder = Color(0xFFFECACA);

  // Pending / Warning / Spam / Roaming
  static const Color spamAmber = Color(0xFFD97706);
  static const Color amberBg = Color(0xFFFFFBEB);
  static const Color amberBorder = Color(0xFFFDE68A);

  // Live Dialing / Outbound AI / Info
  static const Color brandBlue = Color(0xFF2563EB);
  static const Color brandBlueBg = Color(0xFFEFF6FF);
  static const Color brandBlueBorder = Color(0xFFBFDBFE);

  // Contacts / Callbacks / AI Voice Category
  static const Color violet = Color(0xFF7C3AED);
  static const Color violetBg = Color(0xFFF5F3FF);
  static const Color violetBorder = Color(0xFFDDD6FE);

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

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
      surface: surfaceBg,
      primary: primaryTeal,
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
      bodyMedium: _baseText(13.5, FontWeight.w500, color: inkSecondary, height: 1.45),
      bodySmall: _baseText(12, FontWeight.w500, color: inkMuted),
      labelLarge: _baseText(14.5, FontWeight.w700),
      labelMedium: _baseText(12, FontWeight.w700),
      labelSmall: _baseText(11, FontWeight.w700),
    );

    return ThemeData(
      useMaterial3: true,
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
        color: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: const BorderSide(color: borderLight),
        ),
        margin: EdgeInsets.zero,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(28),
        ),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: ink,
        contentTextStyle: _baseText(13.5, FontWeight.w600, color: Colors.white),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: const Color(0xFFF8FAFC),
        labelStyle: _baseText(13.5, FontWeight.w600, color: inkMuted),
        hintStyle: _baseText(13.5, FontWeight.w500, color: const Color(0xFF94A3B8)),
        helperStyle: _baseText(12, FontWeight.w500, color: inkMuted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFDCE4F0)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFFDCE4F0)),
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
          shape: const StadiumBorder(),
          elevation: 0,
          textStyle: _baseText(14.5, FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 46),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: const StadiumBorder(),
          side: const BorderSide(color: Color(0xFFD4DEE9)),
          foregroundColor: ink,
          textStyle: _baseText(14, FontWeight.w700),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          shape: const StadiumBorder(),
          textStyle: _baseText(13.5, FontWeight.w700),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: const StadiumBorder(),
        side: const BorderSide(color: borderLight),
        backgroundColor: Colors.white,
        labelStyle: _baseText(12.5, FontWeight.w600),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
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
            color: selected ? primaryTeal : inkMuted,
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
