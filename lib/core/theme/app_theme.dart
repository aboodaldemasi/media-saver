import 'package:flutter/material.dart';

class AppColors {
  static const primary = Color(0xFF6C5CE7);
  static const primaryDeep = Color(0xFF4F3BD1);
  static const primarySoft = Color(0xFFEDEAFF);
  static const mint = Color(0xFF00C2A8);
  static const sky = Color(0xFF4F8BFF);
  static const coral = Color(0xFFFF7A59);
  static const amber = Color(0xFFF5A524);

  static const bgLight = Color(0xFFF4F5FB);
  static const surfaceLight = Color(0xFFFFFFFF);
  static const surfaceAltLight = Color(0xFFFAFBFF);
  static const borderLight = Color(0xFFE9EAF3);
  static const textLight = Color(0xFF11142B);
  static const textMutedLight = Color(0xFF6E7490);

  static const bgDark = Color(0xFF0A0E1C);
  static const surfaceDark = Color(0xFF121830);
  static const surfaceAltDark = Color(0xFF181F3B);
  static const borderDark = Color(0xFF232B4A);
  static const textDark = Color(0xFFF5F6FF);
  static const textMutedDark = Color(0xFF9AA3C4);

  static const success = Color(0xFF17B26A);
  static const error = Color(0xFFF0485B);

  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF7B5CFF), Color(0xFF4F8BFF), Color(0xFF00C2A8)],
  );

  static const primaryGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [Color(0xFF7B5CFF), Color(0xFF5A7BFF)],
  );

  static const progressGradient = LinearGradient(
    colors: [Color(0xFF7B5CFF), Color(0xFF4F8BFF), Color(0xFF00C2A8)],
  );

  static Color card(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? surfaceDark
          : surfaceLight;

  static Color muted(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? textMutedDark
          : textMutedLight;

  static Color border(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark
          ? borderDark
          : borderLight;
}

class AppTheme {
  static ThemeData get lightTheme => _build(Brightness.light);
  static ThemeData get darkTheme => _build(Brightness.dark);

  static TextTheme _textTheme(Color color) {
    TextStyle t(double size, FontWeight weight,
            {double? height, Color? c}) =>
        TextStyle(
          fontFamily: 'Cairo',
          fontSize: size,
          fontWeight: weight,
          height: height,
          color: c ?? color,
        );

    return TextTheme(
      displayLarge: t(44, FontWeight.w800, height: 1.15),
      displayMedium: t(36, FontWeight.w800, height: 1.2),
      displaySmall: t(30, FontWeight.w700, height: 1.2),
      headlineLarge: t(26, FontWeight.w800, height: 1.25),
      headlineMedium: t(23, FontWeight.w700, height: 1.25),
      headlineSmall: t(20, FontWeight.w700, height: 1.3),
      titleLarge: t(18, FontWeight.w700, height: 1.35),
      titleMedium: t(16, FontWeight.w600, height: 1.4),
      titleSmall: t(14, FontWeight.w600, height: 1.4),
      bodyLarge: t(15, FontWeight.w500, height: 1.6),
      bodyMedium: t(13.5, FontWeight.w500, height: 1.6),
      bodySmall: t(12, FontWeight.w500, height: 1.5),
      labelLarge: t(14, FontWeight.w600),
      labelMedium: t(12, FontWeight.w600),
      labelSmall: t(10.5, FontWeight.w600),
    );
  }

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final surface = isDark ? AppColors.surfaceDark : AppColors.surfaceLight;
    final bg = isDark ? AppColors.bgDark : AppColors.bgLight;
    final text = isDark ? AppColors.textDark : AppColors.textLight;
    final muted = isDark ? AppColors.textMutedDark : AppColors.textMutedLight;
    final border = isDark ? AppColors.borderDark : AppColors.borderLight;
    final primary = isDark ? const Color(0xFF9B8CFF) : AppColors.primary;

    final scheme = ColorScheme(
      brightness: brightness,
      primary: primary,
      onPrimary: Colors.white,
      primaryContainer:
          isDark ? const Color(0xFF2A2350) : AppColors.primarySoft,
      onPrimaryContainer:
          isDark ? const Color(0xFFE7E2FF) : AppColors.primaryDeep,
      secondary: AppColors.mint,
      onSecondary: const Color(0xFF00382F),
      secondaryContainer:
          isDark ? const Color(0xFF0C3A35) : const Color(0xFFD9FFF8),
      onSecondaryContainer:
          isDark ? const Color(0xFFB8FFF2) : const Color(0xFF00584A),
      tertiary: AppColors.coral,
      onTertiary: Colors.white,
      tertiaryContainer:
          isDark ? const Color(0xFF4A2016) : const Color(0xFFFFE7E0),
      onTertiaryContainer:
          isDark ? const Color(0xFFFFD7CC) : const Color(0xFF7A2410),
      error: AppColors.error,
      onError: Colors.white,
      errorContainer:
          isDark ? const Color(0xFF4A1520) : const Color(0xFFFFE4E7),
      onErrorContainer:
          isDark ? const Color(0xFFFFD5DA) : const Color(0xFF8A1023),
      surface: surface,
      onSurface: text,
      surfaceContainerLowest: bg,
      surfaceContainerLow: isDark ? AppColors.surfaceAltDark : Colors.white,
      surfaceContainer: isDark ? AppColors.surfaceDark : Colors.white,
      surfaceContainerHigh:
          isDark ? AppColors.surfaceAltDark : AppColors.surfaceAltLight,
      surfaceContainerHighest:
          isDark ? const Color(0xFF232B4A) : const Color(0xFFEDEFF7),
      onSurfaceVariant: muted,
      outline: border,
      outlineVariant: border,
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: isDark ? AppColors.textDark : AppColors.textLight,
      onInverseSurface: isDark ? AppColors.textLight : AppColors.textDark,
      inversePrimary: AppColors.primary,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      fontFamily: 'Cairo',
      scaffoldBackgroundColor: bg,
      textTheme: _textTheme(text),
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: true,
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        foregroundColor: text,
        titleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: text,
        ),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        color: surface,
        surfaceTintColor: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: border),
        ),
      ),
      dividerTheme: DividerThemeData(color: border, thickness: 1, space: 1),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: primary,
          foregroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(64, 50),
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          minimumSize: const Size(64, 50),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: text,
          minimumSize: const Size(64, 48),
          side: BorderSide(color: border, width: 1.2),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: primary,
          textStyle: const TextStyle(
            fontFamily: 'Cairo',
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isDark ? AppColors.surfaceAltDark : const Color(0xFFF7F8FD),
        hintStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 13.5,
          color: muted.withValues(alpha: 0.75),
        ),
        labelStyle: TextStyle(fontFamily: 'Cairo', color: muted),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: primary, width: 1.6),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.error, width: 1.4),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.error, width: 1.6),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: isDark ? AppColors.surfaceAltDark : Colors.white,
        selectedColor: primary.withValues(alpha: 0.14),
        labelStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: text,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: primary,
        ),
        side: BorderSide(color: border),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF232B4A) : AppColors.textLight,
        contentTextStyle: const TextStyle(
          fontFamily: 'Cairo',
          fontSize: 13,
          color: Colors.white,
        ),
        actionTextColor: const Color(0xFF8FE9DA),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
        insetPadding: const EdgeInsets.all(16),
        elevation: 6,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: surface,
        modalBackgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        showDragHandle: false,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        titleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 18,
          fontWeight: FontWeight.w700,
          color: text,
        ),
        contentTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 13.5,
          height: 1.6,
          color: text,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.white
              : (isDark ? AppColors.textMutedDark : Colors.white),
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? primary
              : (isDark ? AppColors.borderDark : const Color(0xFFD8DCE9)),
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: primary,
        inactiveTrackColor: isDark ? AppColors.borderDark : border,
        thumbColor: Colors.white,
        overlayColor: primary.withValues(alpha: 0.12),
        trackHeight: 6,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 9,
          elevation: 2,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: primary,
        linearTrackColor: isDark ? AppColors.borderDark : border,
        circularTrackColor: isDark ? AppColors.borderDark : border,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: border),
        ),
        textStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: text,
        ),
      ),
      listTileTheme: ListTileThemeData(
        iconColor: muted,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        titleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 14,
          fontWeight: FontWeight.w600,
          color: text,
        ),
        subtitleTextStyle: TextStyle(
          fontFamily: 'Cairo',
          fontSize: 12,
          color: muted,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
        ),
      ),
      badgeTheme: const BadgeThemeData(
        backgroundColor: AppColors.coral,
        textColor: Colors.white,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: primary.withValues(alpha: 0.12),
        labelTextStyle: WidgetStatePropertyAll(
          TextStyle(
            fontFamily: 'Cairo',
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: text,
          ),
        ),
      ),
    );
  }
}
