import 'package:flutter/material.dart';

/// Amader Train premium design system (v2.18.0).
///
/// Three looks share one brand voice (Noto Sans Bengali, generous
/// radii, soft shadows, gold accents):
/// * Light / Dark — deep forest green + gold on warm ivory
///   (light) and deep green-black (dark), with an accent picker.
/// * Premium — deep navy-teal base with warm gold accents,
///   deeper card shadows and subtle gradient surfaces. Premium
///   re-skins both brightnesses (its dark variant is the deep
///   navy-teal showcase); picking it in Settings also switches
///   to dark mode so the showcase look appears at once.
///
/// Cross-platform safety: every effect is gradients, shadows and
/// opacity only — no backdrop blur or custom shaders — so the
/// same surfaces render smoothly on Android (Impeller/Skia) and
/// iOS (Metal). Page transitions are platform-adaptive (Cupertino
/// swipe-back on iOS/macOS, fade-rise elsewhere) and
/// [PremiumScrollBehavior] gives each platform its native scroll
/// physics; plug it into `MaterialApp.scrollBehavior` to apply
/// it app-wide. Bangla text never uses letter-spacing (it breaks
/// conjunct shaping), and text styles keep comfortable line
/// heights so large system font sizes wrap instead of clipping.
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

  // ---- Premium theme (v2.18.0): deep navy-teal + warm gold ----

  static const navy900 = Color(0xFF050F18);
  static const navy800 = Color(0xFF0A1F30);
  static const navy700 = Color(0xFF0B2A3F);
  static const teal700 = Color(0xFF0B5563);
  static const teal600 = Color(0xFF0E7A6B);
  static const teal400 = Color(0xFF35C4B5);
  static const premiumGold = Color(0xFFE8B34B);
  static const premiumGoldDeep = Color(0xFFB98A1C);
  static const premiumInk = Color(0xFFE6F0F2);
  static const premiumInkSoft = Color(0xFFA8BEC6);

  /// Premium hero gradient: navy melting into teal.
  static const premiumHeroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [navy700, teal700, teal600],
  );

  /// Premium warm-gold gradient for buttons and medallions.
  static const premiumGoldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [gold300, premiumGold, premiumGoldDeep],
  );

  /// Subtle premium card surface (dark): a whisper of navy-teal
  /// light from the top-left, never a heavy effect.
  static const premiumCardGradientDark = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Color(0xFF112C3F), Color(0xFF0B1E2E)],
  );

  /// Subtle premium card surface (light).
  static const premiumCardGradientLight = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [Colors.white, Color(0xFFF0F6F5)],
  );

  // ---- Position-source tier colours (one meaning, every theme) ----

  /// Verified passenger GPS — green.
  static const tierVerified = Color(0xFF1B8A5A);
  static const tierVerifiedDeep = Color(0xFF0E6B43);

  /// Single passenger report — amber (dark ink on top).
  static const tierSingle = Color(0xFFF9A825);
  static const tierSingleDeep = Color(0xFFF57F17);
  static const tierSingleInk = Color(0xFF2A1A00);

  /// Timetable estimate — violet.
  static const tierEstimate = Color(0xFF7C3AED);
  static const tierEstimateDeep = Color(0xFF5B21B6);
}

abstract final class AppTheme {
  static const _font = 'NotoSansBengali';
  static const _fallback = ['Roboto'];

  static TextTheme _textTheme(Color onSurface, Color onSurfaceVariant) {
    // Deliberately no letterSpacing parameter: letter-spacing
    // breaks Bangla conjunct shaping, so it cannot creep back
    // in through this helper.
    TextStyle s(double size, FontWeight w, {double? h}) => TextStyle(
          fontFamily: _font,
          fontFamilyFallback: _fallback,
          fontSize: size,
          fontWeight: w,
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
      bodySmall:
          s(12.5, FontWeight.w400, h: 1.45).copyWith(color: onSurfaceVariant),
      // No letter-spacing anywhere: it breaks Bangla conjunct
      // shaping (যুক্তাক্ষর). Weight and size carry the hierarchy.
      labelLarge: s(14.5, FontWeight.w700, h: 1.35),
      labelMedium: s(12.5, FontWeight.w700, h: 1.35),
      labelSmall: s(11, FontWeight.w700, h: 1.35),
    );
  }

  /// Accent choices (v2.15.0 theme picker). The green-gold
  /// concept palette stays the default. The `premium` entry is
  /// the third theme (v2.18.0): selecting it re-skins the whole
  /// app in deep navy-teal + warm gold (see [premiumDark] /
  /// [premiumLight]); Settings also flips to dark mode on pick
  /// so the deep showcase variant shows immediately.
  static const Map<String, Color> accents = {
    'green_gold': AppColors.gold500,
    'blue': Color(0xFF2E6BE6),
    'maroon': Color(0xFF9B2C4A),
    'teal': Color(0xFF14919B),
    'premium': AppColors.premiumGold,
  };

  /// Accent key that activates the premium theme.
  static const String premiumAccentName = 'premium';

  /// True when [accentName] selects the premium theme.
  static bool isPremiumAccent(String accentName) =>
      accentName == premiumAccentName;

  /// True when [scheme] is a premium (navy-teal) scheme, so
  /// widgets can pick premium gradients/shadows from the theme
  /// alone — no extra state lookup. Keyed on the primary colour
  /// values only the premium schemes use.
  static bool isPremiumScheme(ColorScheme scheme) =>
      scheme.primary == AppColors.teal400 ||
      scheme.primary == AppColors.teal700;

  /// Card surface gradient for [scheme]: the subtle premium
  /// gradient in the premium theme, flat surface colour
  /// otherwise (returned as a two-stop same-colour gradient so
  /// callers can always use a gradient slot).
  static LinearGradient cardGradient(ColorScheme scheme) {
    if (isPremiumScheme(scheme)) {
      return scheme.brightness == Brightness.dark
          ? AppColors.premiumCardGradientDark
          : AppColors.premiumCardGradientLight;
    }
    return LinearGradient(colors: [scheme.surface, scheme.surface]);
  }

  /// Hero/button gradient for [scheme] (premium-aware).
  static LinearGradient heroGradientFor(ColorScheme scheme) =>
      isPremiumScheme(scheme)
          ? AppColors.premiumHeroGradient
          : AppColors.heroGradient;

  /// Gold gradient for [scheme] (premium-aware).
  static LinearGradient goldGradientFor(ColorScheme scheme) =>
      isPremiumScheme(scheme)
          ? AppColors.premiumGoldGradient
          : AppColors.goldGradient;

  static ThemeData lightWith(String accentName) {
    if (isPremiumAccent(accentName)) return premiumLight;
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
      onSecondaryContainer: const Color(0xFF4A3603),
      tertiary: const Color(0xFF2E7D6B),
      onTertiary: Colors.white,
      tertiaryContainer: const Color(0xFFD3EEE6),
      onTertiaryContainer: const Color(0xFF0B332A),
      error: const Color(0xFFB3261E),
      onError: Colors.white,
      errorContainer: const Color(0xFFF9DEDC),
      onErrorContainer: const Color(0xFF410E0B),
      surface: const Color(0xFFFFFDF8),
      onSurface: AppColors.ink,
      onSurfaceVariant: AppColors.inkSoft,
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: const Color(0xFFF8F3E8),
      surfaceContainer: AppColors.cream,
      surfaceContainerHigh: const Color(0xFFEFE6D2),
      surfaceContainerHighest: const Color(0xFFE7DCC2),
      outline: const Color(0xFFB9AC8D),
      outlineVariant: const Color(0xFFE2D8BE),
      shadow: AppColors.green900,
      scrim: AppColors.green900,
      inverseSurface: AppColors.green900,
      onInverseSurface: const Color(0xFFEAF5EE),
      inversePrimary: AppColors.green300,
    );
    return _base(scheme, AppColors.ivory, accent);
  }

  static ThemeData get light => lightWith('green_gold');

  static ThemeData darkWith(String accentName) {
    if (isPremiumAccent(accentName)) return premiumDark;
    final accent = accents[accentName] ?? AppColors.gold500;
    final scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.green400,
      onPrimary: const Color(0xFF06281A),
      primaryContainer: const Color(0xFF14532D),
      onPrimaryContainer: AppColors.green100,
      secondary: accent,
      onSecondary: const Color(0xFF3A2A02),
      secondaryContainer: const Color(0xFF4A3A0E),
      onSecondaryContainer: AppColors.gold100,
      tertiary: const Color(0xFF6FC7B2),
      onTertiary: const Color(0xFF06332A),
      tertiaryContainer: const Color(0xFF14453A),
      onTertiaryContainer: const Color(0xFFD3EEE6),
      error: const Color(0xFFF2B8B5),
      onError: const Color(0xFF601410),
      errorContainer: const Color(0xFF8C1D18),
      onErrorContainer: const Color(0xFFF9DEDC),
      surface: AppColors.darkSurface,
      onSurface: AppColors.darkInk,
      onSurfaceVariant: const Color(0xFFB9CDBF),
      surfaceContainerLowest: const Color(0xFF0A1810),
      surfaceContainerLow: const Color(0xFF122419),
      surfaceContainer: AppColors.darkSurfaceHigh,
      surfaceContainerHigh: const Color(0xFF21382A),
      surfaceContainerHighest: const Color(0xFF2B4636),
      outline: const Color(0xFF4A6B57),
      outlineVariant: const Color(0xFF2B4636),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: const Color(0xFFEAF5EE),
      onInverseSurface: AppColors.green900,
      inversePrimary: AppColors.green700,
    );
    return _base(scheme, AppColors.darkBg, accent);
  }

  static ThemeData get dark => darkWith('green_gold');

  /// Premium theme, dark showcase variant: deep navy-teal base,
  /// warm gold accents, deeper shadows (see `_base` premium
  /// tweaks). This is the look the Settings premium card picks.
  static ThemeData get premiumDark {
    const scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: AppColors.teal400,
      onPrimary: Color(0xFF04211D),
      primaryContainer: Color(0xFF0E3A3A),
      onPrimaryContainer: Color(0xFFBFEFE6),
      secondary: AppColors.premiumGold,
      onSecondary: Color(0xFF3A2A02),
      secondaryContainer: Color(0xFF5C430A),
      onSecondaryContainer: AppColors.gold100,
      tertiary: Color(0xFF7DD3FC),
      onTertiary: Color(0xFF082F49),
      tertiaryContainer: Color(0xFF0C3A52),
      onTertiaryContainer: Color(0xFFD9F0FD),
      error: Color(0xFFF2B8B5),
      onError: Color(0xFF601410),
      errorContainer: Color(0xFF8C1D18),
      onErrorContainer: Color(0xFFF9DEDC),
      surface: Color(0xFF0B1E2E),
      onSurface: AppColors.premiumInk,
      onSurfaceVariant: AppColors.premiumInkSoft,
      surfaceContainerLowest: Color(0xFF071523),
      surfaceContainerLow: Color(0xFF0E2436),
      surfaceContainer: Color(0xFF12303F),
      surfaceContainerHigh: Color(0xFF18394C),
      surfaceContainerHighest: Color(0xFF21465C),
      outline: Color(0xFF3D6A80),
      outlineVariant: Color(0xFF1D3A4A),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: Color(0xFFE6F0F2),
      onInverseSurface: AppColors.navy800,
      inversePrimary: AppColors.teal700,
    );
    return _base(
      scheme,
      AppColors.navy900,
      AppColors.premiumGold,
      premium: true,
    );
  }

  /// Premium theme, light variant: pale teal-ivory surfaces with
  /// deep navy-teal primary and warm gold accents, so Light mode
  /// stays light while keeping the premium identity.
  static ThemeData get premiumLight {
    const scheme = ColorScheme(
      brightness: Brightness.light,
      primary: AppColors.teal700,
      onPrimary: Colors.white,
      primaryContainer: Color(0xFFD3ECEF),
      onPrimaryContainer: Color(0xFF062A33),
      secondary: AppColors.premiumGoldDeep,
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
      surface: Color(0xFFFBFDFC),
      onSurface: Color(0xFF12262B),
      onSurfaceVariant: Color(0xFF47616A),
      surfaceContainerLowest: Colors.white,
      surfaceContainerLow: Color(0xFFF2F7F6),
      surfaceContainer: Color(0xFFE7F0EE),
      surfaceContainerHigh: Color(0xFFD9E8E4),
      surfaceContainerHighest: Color(0xFFC9DDD8),
      outline: Color(0xFF7FA3AD),
      outlineVariant: Color(0xFFCFE0DC),
      shadow: AppColors.navy800,
      scrim: AppColors.navy800,
      inverseSurface: AppColors.navy800,
      onInverseSurface: Color(0xFFE6F0F2),
      inversePrimary: AppColors.teal400,
    );
    return _base(
      scheme,
      const Color(0xFFEFF4F3),
      AppColors.premiumGoldDeep,
      premium: true,
    );
  }

  static ThemeData _base(
    ColorScheme scheme,
    Color scaffoldBg,
    Color accent, {
    bool premium = false,
  }) {
    final isLight = scheme.brightness == Brightness.light;
    final radius = BorderRadius.circular(premium ? 22 : 20);
    return ThemeData(
      useMaterial3: true,
      brightness: scheme.brightness,
      colorScheme: scheme,
      fontFamily: _font,
      fontFamilyFallback: _fallback,
      textTheme: _textTheme(scheme.onSurface, scheme.onSurfaceVariant),
      scaffoldBackgroundColor: scaffoldBg,
      visualDensity: VisualDensity.standard,
      // Platform-adaptive transitions: Cupertino slide with
      // swipe-back on iOS/macOS (native feel, brand colours
      // unchanged), the premium fade-rise elsewhere.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: PremiumPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: PremiumPageTransitionsBuilder(),
          TargetPlatform.linux: PremiumPageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: premium
            ? (isLight ? AppColors.teal700 : AppColors.navy800)
            : (isLight ? AppColors.green800 : const Color(0xFF0A1F14)),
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
        // Premium cards sit deeper: higher elevation, stronger
        // shadow. Still plain shadow rendering — equally cheap
        // on Impeller/Skia and Metal.
        elevation: premium ? (isLight ? 3 : 6) : 2,
        shadowColor: scheme.shadow.withValues(
          alpha: premium ? (isLight ? 0.16 : 0.55) : (isLight ? 0.10 : 0.35),
        ),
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
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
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
        elevation: premium ? 8 : 0,
        shadowColor: scheme.shadow.withValues(alpha: 0.35),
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
        backgroundColor: premium
            ? AppColors.navy800
            : (isLight ? AppColors.green900 : AppColors.darkSurfaceHigh),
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

/// Platform-adaptive scroll behaviour: native physics per
/// platform (bouncing on iOS/macOS, clamping elsewhere) with a
/// gold overscroll glow on Android. Plug into
/// `MaterialApp.scrollBehavior` to apply app-wide; individual
/// scroll views may also pass [PremiumScrollBehavior.physicsFor].
class PremiumScrollBehavior extends ScrollBehavior {
  const PremiumScrollBehavior();

  /// Native-feeling physics for the current platform.
  static ScrollPhysics physicsFor(BuildContext context) {
    final platform = Theme.of(context).platform;
    return (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS)
        ? const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          )
        : const ClampingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          );
  }

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => physicsFor(context);

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    // Android keeps its glow (brand gold); iOS gets none —
    // bouncing physics already signals the edge there.
    if (Theme.of(context).platform == TargetPlatform.android) {
      return GlowingOverscrollIndicator(
        axisDirection: details.direction,
        color: AppColors.gold500,
        child: child,
      );
    }
    return child;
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
