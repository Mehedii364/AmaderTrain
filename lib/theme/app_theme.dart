import 'package:flutter/material.dart';

/// Amader Train premium design system (v2.13.0).
///
/// Deep forest green + gold on warm ivory (light) and deep
/// green-black (dark), Noto Sans Bengali typography, generous
/// radii, soft shadows and gold accents throughout. Brand colors
/// match the website and the BANGLADESH UNDISCOVERED palette.
abstract final class AppColors {
  static const green900 = Color(0xFF081C15);
  static const green800 = Color(0xFF0B3D26);
  static const green700 = Color(0xFF0E5A38);
  static const green600 = Color(0xFF127047);
  static const green500 = Color(0xFF1B8A5A);
  static const green400 = Color(0xFF4FB286);
  static const green300 = Color(0xFF8FD3AE);
  static const green100 = Color(0xFFD8EFE2);
  static const green50 = Color(0xFFEFF8F2);

  static const gold700 = Color(0xFF8A6508);
  static const gold600 = Color(0xFFB98A1C);
  static const gold500 = Color(0xFFC9A227);
  static const gold400 = Color(0xFFE3B341);
  static const gold300 = Color(0xFFF0D27A);
  static const gold100 = Color(0xFFF7E8BE);

  static const ivory = Color(0xFFFAF6EF);
  static const cream = Color(0xFFF5EFE3);
  static const ink = Color(0xFF17251D);
  static const inkSoft = Color(0xFF43544A);

  static const darkBg = Color(0xFF08130E);
  static const darkSurface = Color(0xFF0F1F16);
  static const darkSurfaceHigh = Color(0xFF1A2E21);
  static const darkInk = Color(0xFFE8F2EA);

  /// Signature gradient for hero surfaces and premium buttons.
  static const heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [green800, green700, green600],
  );

  static const goldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [gold400, gold500, gold600],
  );
}

abstract final class AppTheme {
  static const _font = 'NotoSansBengali';
  static const _fallback = ['Roboto'];

  static TextTheme _textTheme(Color onSurface, Color onSurfaceVariant) {
    TextStyle s(double size, FontWeight w, {double? ls, double? h}) =>
        TextStyle(
          fontFamily: _font,
          fontFamilyFallback: _fallback,
          fontSize: size,
          fontWeight: w,
          letterSpacing: ls,
          height: h,
          color: onSurface,
        );
    return TextTheme(
      displayLarge: s(34, FontWeight.w700, h: 1.15),
      displayMedium: s(30, FontWeight.w700, h: 1.18),
      headlineLarge: s(26, FontWeight.w700, h: 1.22),
      headlineMedium: s(23, FontWeight.w700, h: 1.25),
      headlineSmall: s(20, FontWeight.w700, h: 1.3),
      titleLarge: s(19, FontWeight.w700, h: 1.3),
      titleMedium: s(16.5, FontWeight.w700, h: 1.35),
      titleSmall: s(14.5, FontWeight.w700, h: 1.35),
      bodyLarge: s(16, FontWeight.w400, h: 1.5),
      bodyMedium: s(14.5, FontWeight.w400, h: 1.5),
      bodySmall: s(12.5, FontWeight.w400, h: 1.45)
          .copyWith(color: onSurfaceVariant),
      labelLarge: s(14.5, FontWeight.w700, ls: 0.2),
      labelMedium: s(12.5, FontWeight.w700, ls: 0.3),
      labelSmall: s(11, FontWeight.w700, ls: 0.4),
    );
  }

  /// Accent choices (v2.15.0 theme picker). The green-gold
  /// concept palette stays the default.
  static const Map<String, Color> accents = {
    'green_gold': AppColors.gold500,
    'blue': Color(0xFF2E6BE6),
    'maroon': Color(0xFF9B2C4A),
    'teal': Color(0xFF14919B),
  };

  static ThemeData lightWith(String accentName) {
    final accent = accents[accentName] ?? AppColors.gold500;
    final scheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.green700,
      onPrimary: Colors.white,
      primaryContainer: AppColors.green100,
      onPrimaryContainer: AppColors.green900,
      secondary: accent,
      onSecondary: Colors.white,
      secondaryContainer: AppColors.gold100,
      onSecondaryContainer: Color(0xFF4A3603),
      tertiary: Color(0xFF2E7D6B),
      onTertiary: Colors.white,
      tertiaryContainer: Color(0xFFD3EEE6),
      onTertiaryContainer: Color(0xFF0B332A),
      error: Color(0xFFB3261E),
      onError: Colors.white,
      errorContainer: Color(0xFFF9DEDC),
      onErrorContainer: Color(0xFF410E0B),
      surface: Color(0xFFFFFDF8),
      onSurface: AppColors.ink,
      onSurfaceVariant: AppColors.inkSoft,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Color(0xFFF8F3E8),
      surfaceContainer: AppColors.cream,
      surfaceContainerHigh: Color(0xFFEFE6D2),
      surfaceContainerHighest: Color(0xFFE7DCC2),
      outline: Color(0xFFB9AC8D),
      outlineVariant: Color(0xFFE2D8BE),
      shadow: AppColors.green900,
      scrim: AppColors.green900,
      inverseSurface: AppColors.green900,
      onInverseSurface: Color(0xFFEAF5EE),
      inversePrimary: AppColors.green300,
    );
    return _base(scheme, AppColors.ivory, accent);
  }

  static ThemeData get light => lightWith('green_gold');

  static ThemeData darkWith(String accentName) {
    final accent = accents[accentName] ?? AppColors.gold500;
    final scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.green400,
      onPrimary: Color(0xFF06281A),
      primaryContainer: Color(0xFF14532D),
      onPrimaryContainer: AppColors.green100,
      secondary: accent,
      onSecondary: Color(0xFF3A2A02),
      secondaryContainer: Color(0xFF4A3A0E),
      onSecondaryContainer: AppColors.gold100,
      tertiary: Color(0xFF6FC7B2),
      onTertiary: Color(0xFF06332A),
      tertiaryContainer: Color(0xFF14453A),
      onTertiaryContainer: Color(0xFFD3EEE6),
      error: Color(0xFFF2B8B5),
      onError: Color(0xFF601410),
      errorContainer: Color(0xFF8C1D18),
      onErrorContainer: Color(0xFFF9DEDC),
      surface: AppColors.darkSurface,
      onSurface: AppColors.darkInk,
      onSurfaceVariant: Color(0xFFB9CDBF),
      surfaceContainerLowest: Color(0xFF0A1810),
      surfaceContainerLow: Color(0xFF122419),
      surfaceContainer: AppColors.darkSurfaceHigh,
      surfaceContainerHigh: Color(0xFF21382A),
      surfaceContainerHighest: Color(0xFF2B4636),
      outline: Color(0xFF4A6B57),
      outlineVariant: Color(0xFF2B4636),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: Color(0xFFEAF5EE),
      onInverseSurface: AppColors.green900,
      inversePrimary: AppColors.green700,
    );
    return _base(scheme, AppColors.darkBg, accent);
  }

  static ThemeData get dark => darkWith('green_gold');

  static ThemeData _base(ColorScheme scheme, Color scaffoldBg, Color accent) {
    final isLight = scheme.brightness == Brightness.light;
    final radius = BorderRadius.circular(20);
    return ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      fontFamily: _font,
          fontFamilyFallback: _fallback,
      textTheme: _textTheme(scheme.onSurface, scheme.onSurfaceVariant),
      scaffoldBackgroundColor: scaffoldBg,
      visualDensity: VisualDensity.standard,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PremiumPageTransitionsBuilder(),
          TargetPlatform.iOS: PremiumPageTransitionsBuilder(),
          TargetPlatform.macOS: PremiumPageTransitionsBuilder(),
          TargetPlatform.windows: PremiumPageTransitionsBuilder(),
          TargetPlatform.linux: PremiumPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: isLight ? AppColors.green800 : const Color(0xFF0A1F14),
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: const TextStyle(
          fontFamily: _font,
          fontFamilyFallback: _fallback,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        shape: Border(
          bottom: BorderSide(color: accent, width: 2),
        ),
      ),
      cardTheme: CardTheme(
        color: scheme.surface,
        elevation: 2,
        shadowColor: scheme.shadow.withValues(alpha: isLight ? 0.10 : 0.35),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: scheme.outlineVariant, width: 1),
        ),
        margin: const EdgeInsets.symmetric(vertical: 5),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontFamily: _font,
          fontFamilyFallback: _fallback,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
          elevation: 2,
          shadowColor: scheme.shadow.withValues(alpha: 0.25),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontFamily: _font,
          fontFamilyFallback: _fallback,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: scheme.primary,
          minimumSize: const Size(0, 50),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
          side: BorderSide(color: scheme.primary, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          textStyle: const TextStyle(
            fontFamily: _font,
          fontFamilyFallback: _fallback,
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          textStyle: const TextStyle(
            fontFamily: _font,
          fontFamilyFallback: _fallback,
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(999),
        ),
        side: BorderSide(color: scheme.outlineVariant),
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.secondaryContainer,
        labelStyle: TextStyle(
          fontFamily: _font,
          fontFamilyFallback: _fallback,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surface,
        hintStyle: TextStyle(
          fontFamily: _font,
          fontFamilyFallback: _fallback,
          color: scheme.onSurfaceVariant.withValues(alpha: 0.75),
        ),
        labelStyle: TextStyle(
          fontFamily: _font,
          fontFamilyFallback: _fallback,
          fontWeight: FontWeight.w700,
          color: scheme.onSurfaceVariant,
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.secondary, width: 1.8),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
        prefixIconColor: scheme.primary,
        suffixIconColor: scheme.onSurfaceVariant,
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        titleTextStyle: TextStyle(
          fontFamily: _font,
          fontFamilyFallback: _fallback,
          fontSize: 15.5,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
        subtitleTextStyle: TextStyle(
          fontFamily: _font,
          fontFamilyFallback: _fallback,
          fontSize: 13,
          color: scheme.onSurfaceVariant,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surface,
        indicatorColor: scheme.secondaryContainer,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: _font,
          fontFamilyFallback: _fallback,
            fontSize: 12,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w400,
            color: scheme.onSurface,
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: accent,
        foregroundColor: AppColors.green900,
        elevation: 4,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
      ),
      dialogTheme: DialogTheme(
        backgroundColor: scheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        titleTextStyle: TextStyle(
          fontFamily: _font,
          fontFamilyFallback: _fallback,
          fontSize: 19,
          fontWeight: FontWeight.w700,
          color: scheme.onSurface,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
        showDragHandle: true,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isLight ? AppColors.green900 : AppColors.darkSurfaceHigh,
        contentTextStyle: const TextStyle(
          fontFamily: _font,
          fontFamilyFallback: _fallback,
          fontSize: 14,
          color: Colors.white,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        elevation: 6,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.secondary,
        linearTrackColor: scheme.surfaceContainer,
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      tabBarTheme: TabBarThemeData(
        labelStyle: const TextStyle(
          fontFamily: _font,
          fontFamilyFallback: _fallback,
          fontSize: 14.5,
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: const TextStyle(
          fontFamily: _font,
          fontFamilyFallback: _fallback,
          fontSize: 14.5,
          fontWeight: FontWeight.w400,
        ),
        indicatorColor: accent,
        indicatorSize: TabBarIndicatorSize.label,
      ),
      iconTheme: IconThemeData(color: scheme.onSurface, size: 24),
    );
  }
}

/// Smooth premium page transition: fade + gentle rise + scale.
class PremiumPageTransitionsBuilder extends PageTransitionsBuilder {
  const PremiumPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.035),
          end: Offset.zero,
        ).animate(curved),
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.985, end: 1).animate(curved),
          child: child,
        ),
      ),
    );
  }
}
