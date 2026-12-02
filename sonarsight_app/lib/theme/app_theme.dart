import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared visual language for SonarSight.
///
/// One navy family on cool gray-blue surfaces (light) or deep navy-black
/// surfaces (dark). Large fills (header, hero, hold-to-speak) use [navy].
///
/// Contrast (WCAG 2.2) vs the page background:
/// - White on [navy] ~12.6:1 AAA
/// - Light mode body text tokens ≥7:1 AAA
/// - Dark mode body text on [pageBackground] ≥7:1 AAA
/// - Disabled controls are exempt from 1.4.3
class AppColors {
  AppColors._();

  /// Live dark-mode flag. Rebuild MaterialApp when this changes.
  static final ValueNotifier<bool> darkModeListenable = ValueNotifier<bool>(
    false,
  );

  static bool get isDark => darkModeListenable.value;

  static void setDarkMode(bool enabled) {
    if (darkModeListenable.value == enabled) return;
    darkModeListenable.value = enabled;
  }

  // Brand fills — same in light and dark (headers stay navy).
  static const Color navy = Color(0xFF0A3268);
  static const Color blue = Color(0xFF0E4C9C);
  static const Color blueMid = Color(0xFF0A3268);
  /// Optional bright blue accent (borders/tracks), never body text in dark.
  static const Color blueLight = Color(0xFFB4D7FF);
  static const Color logoPlate = Color(0xFF071A38);
  static const Color accent = Color(0xFF0A3268);
  static const Color onHeroMuted = Color(0xFFD6E4F5);
  static const Color danger = Color(0xFF9B1C1C);
  static const Color success = Color(0xFF036147);
  static const Color disabled = Color(0xFF94A3B8);

  static Color get pageBackground =>
      isDark ? const Color(0xFF18233A) : const Color(0xFFEEF2F7);

  /// Elevated cards / sheets / dialogs.
  static Color get surface =>
      isDark ? const Color(0xFF2A3A55) : Colors.white;

  static Color get accentSoft =>
      isDark ? const Color(0xFF334766) : const Color(0xFFD9E4F2);

  static Color get cardBorder =>
      isDark ? const Color(0xFFA8C4E8) : const Color(0xFF3D5A80);

  static Color get iconTile =>
      isDark ? const Color(0xFF3A4E70) : const Color(0xFFD9E4F2);

  static Color get inputFill =>
      isDark ? const Color(0xFF24344F) : const Color(0xFFF7F9FC);

  static Color get textPrimary =>
      isDark ? const Color(0xFFF7FAFF) : const Color(0xFF1B2430);

  static Color get textSecondary =>
      isDark ? const Color(0xFFE4ECF6) : const Color(0xFF2F3C48);

  static Color get textMuted =>
      isDark ? const Color(0xFFD2DCEB) : const Color(0xFF3E4A57);

  /// Unselected cards, chips, and keypad keys. White in light, not white in dark.
  static Color get cardFill => isDark ? surface : Colors.white;

  /// Brand emphasis on [surface] / [cardFill] / [pageBackground].
  /// Navy and [blue] are fills only. Dark mode uses near-white, not a second
  /// blue — light-blue-on-navy is too hard to read.
  static Color get onSurfaceBrand =>
      isDark ? const Color(0xFFF7FAFF) : navy;

  /// White / near-white for text and icons on navy / blue fills.
  static const Color onBrandFill = Colors.white;

  static Color get dangerSoft =>
      isDark ? const Color(0xFF5A3030) : const Color(0xFFFECACA);

  static Color get successSoft =>
      isDark ? const Color(0xFF1F4F40) : const Color(0xFFD1FAE5);

  static Color get hairline =>
      isDark ? const Color(0xFF8AA4C4) : const Color(0xFF5C6E82);

  static Color get barrier =>
      isDark ? const Color(0x99000000) : const Color(0x990A3268);

  static Color get shadowTint =>
      isDark ? const Color(0x66000000) : const Color(0x140A3268);

  static Color get shadowStrong =>
      isDark ? const Color(0x99000000) : const Color(0x330A3268);

  static Color get selectionFill =>
      isDark ? const Color(0x668EC0FF) : const Color(0x330E4C9C);

  static const LinearGradient headerGradient = LinearGradient(
    begin: Alignment.centerLeft,
    end: Alignment.centerRight,
    colors: [navy, navy],
  );

  static const LinearGradient heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [navy, navy],
  );

  /// Flat chrome: header + Tap to Speak stay square so menu cards can be the
  /// rounded interactive surfaces.
  static BorderRadius get headerBorderRadius => BorderRadius.zero;

  static BorderRadius get micBorderRadius => BorderRadius.zero;

  static List<BoxShadow> get chromeDropShadow => [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.28),
          blurRadius: 18,
          spreadRadius: 1,
          offset: const Offset(0, 8),
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.14),
          blurRadius: 6,
          offset: const Offset(0, 2),
        ),
      ];

  /// Stronger upward shadow so Tap to Speak lifts off the page content.
  static List<BoxShadow> get chromeLiftShadow => [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.55 : 0.28),
          blurRadius: 18,
          spreadRadius: 1,
          offset: const Offset(0, -8),
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.14),
          blurRadius: 6,
          offset: const Offset(0, -2),
        ),
      ];

  static BoxDecoration get headerDecoration => BoxDecoration(
        color: navy,
        boxShadow: chromeDropShadow,
      );

  static BoxDecoration micDecoration({required bool enabled}) => BoxDecoration(
        color: enabled ? navy : disabled,
        boxShadow: chromeLiftShadow,
      );

  static List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: shadowTint,
          blurRadius: 12,
          offset: const Offset(0, 4),
        ),
      ];

  static List<BoxShadow> get heroShadow => [
        BoxShadow(
          color: shadowStrong,
          blurRadius: 18,
          offset: const Offset(0, 8),
        ),
      ];

  static const SystemUiOverlayStyle statusBarLightIcons = SystemUiOverlayStyle(
    // Transparent so the navy header paints through to the physical top.
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
    systemNavigationBarContrastEnforced: false,
    systemStatusBarContrastEnforced: false,
  );
}

class AppTheme {
  AppTheme._();

  static ThemeData light() => _build(Brightness.light);

  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = ColorScheme.fromSeed(
      seedColor: AppColors.blue,
      brightness: brightness,
      primary: AppColors.blue,
      onPrimary: Colors.white,
      secondary: AppColors.navy,
      onSecondary: Colors.white,
      surface: isDark ? const Color(0xFF2A3A55) : Colors.white,
    );

    final pageBg =
        isDark ? const Color(0xFF18233A) : const Color(0xFFEEF2F7);
    final textPrimary =
        isDark ? const Color(0xFFF7FAFF) : const Color(0xFF1B2430);
    final textSecondary =
        isDark ? const Color(0xFFE4ECF6) : const Color(0xFF2F3C48);
    final textMuted =
        isDark ? const Color(0xFFD2DCEB) : const Color(0xFF3E4A57);
    final inputFill =
        isDark ? const Color(0xFF24344F) : const Color(0xFFF7F9FC);
    final cardBorder =
        isDark ? const Color(0xFFA8C4E8) : const Color(0xFF3D5A80);
    final selectionFill =
        isDark ? const Color(0x668EC0FF) : const Color(0x330E4C9C);

    return ThemeData(
      brightness: brightness,
      useMaterial3: true,
      scaffoldBackgroundColor: pageBg,
      colorScheme: colorScheme,
      visualDensity: VisualDensity.comfortable,
      // Soft fade (+ tiny slide) avoids the double-header flicker from Android's
      // default zoom/slide when every screen shares the same navy chrome.
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _SoftFadePageTransitionsBuilder(),
          TargetPlatform.iOS: _SoftFadePageTransitionsBuilder(),
          TargetPlatform.macOS: _SoftFadePageTransitionsBuilder(),
          TargetPlatform.windows: _SoftFadePageTransitionsBuilder(),
          TargetPlatform.linux: _SoftFadePageTransitionsBuilder(),
          TargetPlatform.fuchsia: _SoftFadePageTransitionsBuilder(),
        },
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: AppColors.navy,
        foregroundColor: Colors.white,
        elevation: 0,
        systemOverlayStyle: AppColors.statusBarLightIcons,
      ),
      cardColor: colorScheme.surface,
      snackBarTheme: const SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: AppColors.navy,
        actionTextColor: AppColors.onHeroMuted,
        closeIconColor: Colors.white,
        contentTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: Colors.white,
        ),
      ),
      tooltipTheme: const TooltipThemeData(
        preferBelow: false,
        textStyle: TextStyle(fontSize: 16, color: Colors.white),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: textPrimary,
        selectionColor: selectionFill,
        selectionHandleColor: AppColors.blue,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputFill,
        labelStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: textPrimary,
        ),
        floatingLabelStyle: TextStyle(
          fontWeight: FontWeight.w700,
          color: AppColors.onSurfaceBrand,
        ),
        hintStyle: TextStyle(
          fontSize: 16,
          height: 1.35,
          color: textMuted,
        ),
        hintMaxLines: 4,
        alignLabelWithHint: true,
        prefixIconColor: AppColors.onSurfaceBrand,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: cardBorder, width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: AppColors.blue, width: 3),
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: cardBorder, width: 2),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppColors.navy,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.disabled,
          disabledForegroundColor: Colors.white,
          elevation: 0,
          minimumSize: const Size(56, 56),
          textStyle: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppColors.navy,
          foregroundColor: Colors.white,
          disabledBackgroundColor: AppColors.disabled,
          minimumSize: const Size(56, 56),
          textStyle: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: AppColors.onSurfaceBrand,
          side: BorderSide(
            color: AppColors.onSurfaceBrand,
            width: 2,
          ),
          minimumSize: const Size(56, 56),
          textStyle: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: textSecondary,
          textStyle: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
          minimumSize: const Size(44, 48),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: colorScheme.surface,
        titleTextStyle: TextStyle(
          color: textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w800,
        ),
        contentTextStyle: TextStyle(
          color: textSecondary,
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: colorScheme.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return Colors.white;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AppColors.blue;
          }
          return cardBorder;
        }),
        trackOutlineColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) {
            return AppColors.blue;
          }
          return AppColors.onSurfaceBrand;
        }),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: AppColors.blue,
        thumbColor: AppColors.onSurfaceBrand,
        inactiveTrackColor: cardBorder,
        overlayColor: selectionFill,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: AppColors.onSurfaceBrand,
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: AppColors.onSurfaceBrand,
          minimumSize: const Size(48, 48),
        ),
      ),
    );
  }
}

/// Gentle cross-fade with a short horizontal ease — smoother than Material's
/// default Android zoom when screens share matching top/bottom chrome.
class _SoftFadePageTransitionsBuilder extends PageTransitionsBuilder {
  const _SoftFadePageTransitionsBuilder();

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
    final outgoing = Tween<double>(begin: 1, end: 0.88).animate(
      CurvedAnimation(
        parent: secondaryAnimation,
        curve: Curves.easeOutCubic,
      ),
    );

    return FadeTransition(
      opacity: curved,
      child: FadeTransition(
        opacity: outgoing,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(0.035, 0),
            end: Offset.zero,
          ).animate(curved),
          child: child,
        ),
      ),
    );
  }
}
