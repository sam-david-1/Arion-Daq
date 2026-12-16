import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'racing_theme.dart';

class MobileTheme {
  static Color get backgroundStart => RacingTheme.current.background;
  static Color get backgroundEnd => RacingTheme.current.backgroundGradientEnd;

  static Color get primaryNeon => RacingTheme.current.secondaryAccent;
  static Color get secondaryNeon => RacingTheme.current.primaryAccent;
  static Color get successGlow => RacingTheme.current.success;
  static Color get dangerGlow => RacingTheme.current.danger;
  static Color get warningGlow => RacingTheme.current.warning;

  static Color get textBright => RacingTheme.current.textPrimary;
  static Color get textMuted => RacingTheme.current.textMuted;

  static BoxDecoration glassDecoration({double radius = 20.0, bool isActive = false}) {
    final isLight = RacingTheme.isLight;
    final fill = isLight
        ? RacingTheme.panel.withValues(alpha: isActive ? 0.96 : 0.88)
        : RacingTheme.elevatedPanel.withValues(alpha: isActive ? 0.85 : 0.65);
    final stroke = isActive
        ? primaryNeon.withValues(alpha: 0.55)
        : (isLight ? RacingTheme.border : Colors.white.withValues(alpha: 0.08));

    return BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: stroke,
        width: isActive ? 1.5 : 1.0,
      ),
      boxShadow: isActive
          ? [
              BoxShadow(
                color: primaryNeon.withValues(alpha: 0.18),
                blurRadius: 20,
                spreadRadius: 1,
              )
            ]
          : isLight
              ? [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  )
                ]
              : [],
    );
  }

  static ThemeData getTheme() {
    final isLight = RacingTheme.isLight;
    final baseTheme = isLight ? ThemeData.light() : ThemeData.dark();

    final headingFont = GoogleFonts.outfit(color: textBright);
    final dataFont = GoogleFonts.firaCode(color: textBright);

    return ThemeData(
      brightness: isLight ? Brightness.light : Brightness.dark,
      scaffoldBackgroundColor: backgroundStart,
      primaryColor: primaryNeon,
      colorScheme: ColorScheme(
        brightness: isLight ? Brightness.light : Brightness.dark,
        primary: primaryNeon,
        onPrimary: RacingTheme.primaryAccentText,
        secondary: secondaryNeon,
        onSecondary: RacingTheme.primaryAccentText,
        error: dangerGlow,
        onError: Colors.white,
        surface: RacingTheme.panel,
        onSurface: textBright,
      ),
      textTheme: baseTheme.textTheme.copyWith(
        displayLarge: dataFont.copyWith(fontWeight: FontWeight.w900, fontSize: 36),
        displayMedium: dataFont.copyWith(fontWeight: FontWeight.bold, fontSize: 28),
        displaySmall: headingFont.copyWith(fontWeight: FontWeight.bold, fontSize: 20),
        bodyLarge: headingFont.copyWith(fontSize: 16),
        bodyMedium: headingFont.copyWith(fontSize: 14),
        bodySmall: headingFont.copyWith(fontSize: 13, color: textMuted),
        labelLarge: headingFont.copyWith(fontWeight: FontWeight.w600, fontSize: 14),
        labelSmall: headingFont.copyWith(fontWeight: FontWeight.w500, fontSize: 12, color: textMuted),
      ),
      dividerTheme: DividerThemeData(color: RacingTheme.border, space: 1, thickness: 1),
      cardTheme: CardThemeData(
        color: RacingTheme.panel,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: RacingTheme.border),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: RacingTheme.primaryAccent,
          foregroundColor: RacingTheme.primaryAccentText,
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: RacingTheme.elevatedPanel,
        contentTextStyle: headingFont.copyWith(fontSize: 13, color: textBright),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: RacingTheme.border),
        ),
      ),
    );
  }
}
