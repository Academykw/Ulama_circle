import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../core/theme/app_theme.dart';

/// The admin dashboard's design system — a clean, light console, distinct from
/// the mobile app's dark emerald look but sharing the Ulama Circle gold.
///
/// Everything visual should come from here rather than from magic numbers in
/// screens: the palette, the spacing scale, the radii, the shadows and a full
/// set of component themes. When a screen needs a one-off, prefer adding a
/// token here so the next screen can reuse it.
class AdminTheme {
  AdminTheme._();

  // ---------------------------------------------------------------------------
  // Palette
  // ---------------------------------------------------------------------------

  static const Color bg = Color(0xFFF4F5F2);
  static const Color surface = Colors.white;

  /// A faint tint for table headers, hovered rows and inset panels — one step
  /// back from `surface` without introducing a new border.
  static const Color surfaceMuted = Color(0xFFFAFAF8);

  // The console is always light with a fixed dark sidebar, so these stay
  // literals rather than following the app's swappable palette.
  static const Color sidebar = Color(0xFF1C1D19);
  static const Color sidebarHover = Color(0x14FFFFFF); // white 8%

  // Neutral ramp, darkest to lightest.
  static const Color ink = Color(0xFF1F201B); // headings, primary text
  static const Color body = Color(0xFF41423B); // long-form body text
  static const Color subtle = Color(0xFF6B6C64); // secondary text, labels
  static const Color faint = Color(0xFF9A9B92); // tertiary, placeholders
  static const Color border = Color(0xFFE6E7E2);
  static const Color borderStrong = Color(0xFFD4D6CE);

  static const Color gold = AppColors.gold;
  static const Color goldDeep = AppColors.goldDeep;
  static const Color olive = AppColors.olive;

  // Semantic colours — use these instead of raw Colors.redAccent etc. so
  // status messaging stays consistent across screens.
  static const Color success = Color(0xFF4F7A3F);
  static const Color warning = Color(0xFFB4802A);
  static const Color danger = Color(0xFFB4473F);
  static const Color info = Color(0xFF3F6B8A);

  // ---------------------------------------------------------------------------
  // Spacing & shape — a 4pt scale. Use these rather than ad-hoc numbers.
  // ---------------------------------------------------------------------------

  static const double space1 = 4;
  static const double space2 = 8;
  static const double space3 = 12;
  static const double space4 = 16;
  static const double space5 = 20;
  static const double space6 = 24;
  static const double space8 = 32;
  static const double space10 = 40;

  static const double radiusSm = 8;
  static const double radiusMd = 12;
  static const double radiusLg = 16;
  static const double radiusPill = 999;

  /// Content never stretches past this, so text stays readable on wide
  /// monitors instead of running the full width of a 32" display.
  static const double maxContentWidth = 1240;

  // ---------------------------------------------------------------------------
  // Elevation — two-stop shadows read as depth; a single large blur reads as
  // a grey smudge, which is what made the old cards look flat.
  // ---------------------------------------------------------------------------

  static List<BoxShadow> get cardShadow => const [
        BoxShadow(
          color: Color(0x0A1F201B),
          blurRadius: 2,
          offset: Offset(0, 1),
        ),
        BoxShadow(
          color: Color(0x0D1F201B),
          blurRadius: 12,
          offset: Offset(0, 4),
        ),
      ];

  /// For things that float above the page: dialogs, menus, hovered cards.
  static List<BoxShadow> get raisedShadow => const [
        BoxShadow(
          color: Color(0x141F201B),
          blurRadius: 6,
          offset: Offset(0, 2),
        ),
        BoxShadow(
          color: Color(0x1F1F201B),
          blurRadius: 28,
          offset: Offset(0, 12),
        ),
      ];

  /// The standard surface card — white, rounded, hairline border + soft depth.
  static BoxDecoration get card => BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(radiusLg),
        border: Border.all(color: border),
        boxShadow: cardShadow,
      );

  /// An inset panel (inside a card): no shadow, tinted ground.
  static BoxDecoration get panel => BoxDecoration(
        color: surfaceMuted,
        borderRadius: BorderRadius.circular(radiusMd),
        border: Border.all(color: border),
      );

  /// Tinted pill for statuses and counts, e.g. `AdminTheme.badge(success)`.
  static BoxDecoration badge(Color color) => BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(radiusPill),
        border: Border.all(color: color.withValues(alpha: 0.28)),
      );

  // ---------------------------------------------------------------------------
  // Typography
  // ---------------------------------------------------------------------------

  /// Petrona — the brand face, used only for the wordmark in the sidebar so it
  /// ties back to the mobile app's splash.
  static TextStyle brand({double size = 20, Color color = Colors.white}) =>
      GoogleFonts.petrona(
        fontSize: size,
        fontWeight: FontWeight.w700,
        color: color,
        letterSpacing: 0.2,
      );

  /// Figures that must line up in a column (tables, stat tiles). Proportional
  /// digits make numbers jitter between rows.
  static TextStyle numeric({
    double size = 14,
    FontWeight weight = FontWeight.w600,
    Color color = ink,
  }) =>
      GoogleFonts.manrope(
        fontSize: size,
        fontWeight: weight,
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  static TextTheme get _textTheme {
    TextStyle m(double size, FontWeight weight, Color color,
            {double spacing = 0, double height = 1.35}) =>
        GoogleFonts.manrope(
          fontSize: size,
          fontWeight: weight,
          color: color,
          letterSpacing: spacing,
          height: height,
        );

    return TextTheme(
      // Page titles.
      headlineMedium: m(28, FontWeight.w800, ink, spacing: -0.4, height: 1.2),
      headlineSmall: m(22, FontWeight.w700, ink, spacing: -0.3, height: 1.25),
      // Card/section headings.
      titleLarge: m(17, FontWeight.w700, ink, spacing: -0.1),
      titleMedium: m(15, FontWeight.w600, ink),
      titleSmall: m(13.5, FontWeight.w600, ink),
      // Body copy.
      bodyLarge: m(15, FontWeight.w400, body, height: 1.5),
      bodyMedium: m(14, FontWeight.w400, body, height: 1.45),
      bodySmall: m(13, FontWeight.w400, subtle, height: 1.4),
      // Field labels, table headers, buttons.
      labelLarge: m(14, FontWeight.w700, ink),
      labelMedium: m(13, FontWeight.w600, subtle),
      labelSmall: m(11.5, FontWeight.w700, faint, spacing: 0.6),
    );
  }

  // ---------------------------------------------------------------------------
  // ThemeData
  // ---------------------------------------------------------------------------

  static ThemeData get theme {
    final text = _textTheme;

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: bg,
      textTheme: text,
      colorScheme: const ColorScheme.light(
        primary: gold,
        onPrimary: sidebar,
        secondary: olive,
        onSecondary: Colors.white,
        surface: surface,
        onSurface: ink,
        error: danger,
        outline: border,
      ),
      dividerTheme: const DividerThemeData(
        color: border,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: surface,
        isDense: true,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: space3, vertical: space3),
        hintStyle: text.bodyMedium?.copyWith(color: faint),
        labelStyle: text.labelMedium,
        floatingLabelStyle: text.labelMedium?.copyWith(color: goldDeep),
        border: _fieldBorder(border),
        enabledBorder: _fieldBorder(border),
        focusedBorder: _fieldBorder(gold, width: 1.6),
        errorBorder: _fieldBorder(danger),
        focusedErrorBorder: _fieldBorder(danger, width: 1.6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: gold,
          foregroundColor: sidebar,
          disabledBackgroundColor: border,
          disabledForegroundColor: faint,
          padding: const EdgeInsets.symmetric(
              horizontal: space5, vertical: space3 + 2),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSm)),
          textStyle: text.labelLarge,
          elevation: 0,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ink,
          side: const BorderSide(color: borderStrong),
          padding: const EdgeInsets.symmetric(
              horizontal: space5, vertical: space3 + 2),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSm)),
          textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: goldDeep,
          textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w600),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radiusSm)),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: subtle,
          hoverColor: ink.withValues(alpha: 0.06),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusLg)),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium,
      ),
      dataTableTheme: DataTableThemeData(
        headingRowColor: const WidgetStatePropertyAll(surfaceMuted),
        headingTextStyle: text.labelSmall?.copyWith(color: subtle),
        dataTextStyle: text.bodyMedium?.copyWith(color: ink),
        dividerThickness: 1,
        headingRowHeight: 44,
        dataRowMinHeight: 52,
        dataRowMaxHeight: 64,
      ),
      chipTheme: ChipThemeData(
        backgroundColor: surfaceMuted,
        side: const BorderSide(color: border),
        labelStyle: text.labelMedium!,
        padding:
            const EdgeInsets.symmetric(horizontal: space2, vertical: space1),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusPill)),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: sidebar,
          borderRadius: BorderRadius.circular(radiusSm),
        ),
        textStyle: text.bodySmall?.copyWith(color: Colors.white),
        padding:
            const EdgeInsets.symmetric(horizontal: space3, vertical: space2),
        waitDuration: const Duration(milliseconds: 400),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: sidebar,
        contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(radiusSm)),
        elevation: 0,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: gold,
        linearTrackColor: border,
        circularTrackColor: border,
      ),
      scrollbarTheme: const ScrollbarThemeData(
        thickness: WidgetStatePropertyAll(8),
        radius: Radius.circular(radiusSm),
        thumbColor: WidgetStatePropertyAll(borderStrong),
        crossAxisMargin: 2,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? sidebar : Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.selected) ? gold : border),
      ),
      checkboxTheme: CheckboxThemeData(
        fillColor: WidgetStateProperty.resolveWith((s) =>
            s.contains(WidgetState.selected) ? gold : Colors.transparent),
        checkColor: const WidgetStatePropertyAll(sidebar),
        side: const BorderSide(color: borderStrong, width: 1.5),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusMd),
          side: const BorderSide(color: border),
        ),
        textStyle: text.bodyMedium,
      ),
    );
  }

  static OutlineInputBorder _fieldBorder(Color color, {double width = 1}) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(radiusSm),
        borderSide: BorderSide(color: color, width: width),
      );
}
