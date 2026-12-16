import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../services/parameter_registry.dart';
import 'arion_themes.dart';

class RacingTheme {
  static ArionThemePreset _current = ArionThemes.presets.first;
  static ArionThemePreset get current => _current;

  // Brand Palette (live-updated when theme preset changes)
  static Color background = _current.background;
  static Color panel = _current.panel;
  static Color elevatedPanel = _current.elevatedPanel;
  static Color border = _current.border;

  static Color primaryAccent = _current.primaryAccent;
  static Color secondaryAccent = _current.secondaryAccent;
  static Color primaryAccentText = _current.primaryAccentText;
  static Color warning = _current.warning;
  static Color danger = _current.danger;
  static Color success = _current.success;

  static Color textPrimary = _current.textPrimary;
  static Color textSecondary = _current.textSecondary;
  static Color textMuted = _current.textMuted;
  static Color gridLine = _current.gridLine;
  static Color chatBubble = _current.chatBubble;

  static bool get isLight => _current.isLight;

  static void applyPreset(ArionThemePreset preset) {
    _current = preset;
    background = preset.background;
    panel = preset.panel;
    elevatedPanel = preset.elevatedPanel;
    border = preset.border;
    primaryAccent = preset.primaryAccent;
    secondaryAccent = preset.secondaryAccent;
    primaryAccentText = preset.primaryAccentText;
    warning = preset.warning;
    danger = preset.danger;
    success = preset.success;
    textPrimary = preset.textPrimary;
    textSecondary = preset.textSecondary;
    textMuted = preset.textMuted;
    gridLine = preset.gridLine;
    chatBubble = preset.chatBubble;
  }

  static void setLightMode(bool isLight) {
    applyPreset(
      ArionThemes.byId(isLight ? ArionThemes.lightThemeId : ArionThemes.defaultThemeId),
    );
  }

  static BoxDecoration cardDecoration({
    double radius = 10.0,
    Color? borderColor,
    Color? backgroundColor,
    bool highlight = false,
  }) {
    return BoxDecoration(
      color: backgroundColor ?? panel,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(
        color: highlight ? primaryAccent.withValues(alpha: 0.7) : (borderColor ?? border),
        width: highlight ? 1.2 : 1.0,
      ),
      boxShadow: _current.isLight
          ? [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ]
          : highlight
              ? [
                  BoxShadow(
                    color: primaryAccent.withValues(alpha: 0.12),
                    blurRadius: 18,
                    spreadRadius: 1,
                  ),
                ]
              : [],
    );
  }

  static ThemeData getTheme() {
    final brightness = _current.isLight ? Brightness.light : Brightness.dark;
    final baseTheme = _current.isLight ? ThemeData.light() : ThemeData.dark();

    final labelFont = GoogleFonts.inter(color: textPrimary);
    final dataFont = GoogleFonts.jetBrainsMono(color: textPrimary);

    return ThemeData(
      brightness: brightness,
      scaffoldBackgroundColor: background,
      primaryColor: primaryAccent,
      colorScheme: ColorScheme(
        brightness: brightness,
        primary: primaryAccent,
        onPrimary: primaryAccentText,
        secondary: secondaryAccent,
        onSecondary: primaryAccentText,
        error: danger,
        onError: Colors.white,
        surface: panel,
        onSurface: textPrimary,
      ),
      textTheme: baseTheme.textTheme.copyWith(
        displayLarge: dataFont.copyWith(fontWeight: FontWeight.bold, fontSize: 32),
        displayMedium: dataFont.copyWith(fontWeight: FontWeight.bold, fontSize: 24),
        displaySmall: dataFont.copyWith(fontWeight: FontWeight.bold, fontSize: 18),
        bodyLarge: labelFont.copyWith(fontSize: 16),
        bodyMedium: labelFont.copyWith(fontSize: 14),
        bodySmall: labelFont.copyWith(fontSize: 13, color: textSecondary),
        labelLarge: labelFont.copyWith(fontWeight: FontWeight.bold, fontSize: 14),
        labelSmall: labelFont.copyWith(fontWeight: FontWeight.w500, fontSize: 13, color: textMuted),
      ),
      dividerTheme: DividerThemeData(
        color: border,
        space: 1,
        thickness: 1,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: panel,
        elevation: 0,
        centerTitle: false,
        iconTheme: IconThemeData(color: textPrimary),
        shape: Border(bottom: BorderSide(color: border, width: 1)),
        titleTextStyle: labelFont.copyWith(
          color: textPrimary,
          fontSize: 14,
          fontWeight: FontWeight.bold,
          letterSpacing: 1.0,
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(border),
        trackColor: WidgetStateProperty.all(Colors.transparent),
        thickness: WidgetStateProperty.all(6.0),
        radius: const Radius.circular(3.0),
      ),
      cardTheme: CardThemeData(
        color: panel,
        elevation: 0,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: border, width: 1),
          borderRadius: BorderRadius.circular(10),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: primaryAccent,
          foregroundColor: primaryAccentText,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
          textStyle: labelFont.copyWith(fontWeight: FontWeight.bold, fontSize: 13),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: textPrimary,
          side: BorderSide(color: border),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: textSecondary,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: elevatedPanel,
        contentTextStyle: labelFont.copyWith(fontSize: 13, color: textPrimary),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: border),
        ),
      ),
    );
  }

  static TextStyle get chartTextStyle => GoogleFonts.jetBrainsMono(
        color: textPrimary,
        fontSize: 12,
      );

  static TextStyle get chartTitleStyle => GoogleFonts.inter(
        color: textPrimary,
        fontSize: 13,
        fontWeight: FontWeight.bold,
      );

  /// Canonical, theme-harmonized color for a parameter across every screen,
  /// sidebar checkbox, param dot, histogram, and chart trace.
  ///
  /// Uses canonical parameter identity (displayName / channel key) rather than
  /// list index so colors never shift when channels are toggled or reordered,
  /// and keeps related brake/IMU channels visually distinct.
  static Color channelColor(String channelName) {
    final param = ParameterRegistry().getParameter(channelName);
    final canonical = '${param.displayName} ${param.rawName}'.toLowerCase();
    final isLightMode = _current.isLight;

    // Brakes (5 distinct high-contrast hues instead of one shared red)
    if (canonical.contains('front brake')) return _current.danger;
    if (canonical.contains('rear brake')) {
      return isLightMode ? const Color(0xFFEA580C) : const Color(0xFFFF8A3D);
    }
    if (canonical.contains('brake bias')) {
      return isLightMode ? const Color(0xFFDB2777) : const Color(0xFFF472B6);
    }
    if (canonical.contains('brake rate')) {
      return isLightMode ? const Color(0xFF7C3AED) : const Color(0xFFA78BFA);
    }
    if (canonical.contains('total brake')) {
      return isLightMode ? const Color(0xFFE11D48) : const Color(0xFFFB7185);
    }
    if (canonical.contains('brake') || canonical.contains('bps')) {
      return _current.danger;
    }

    // Throttle & Lap Delta
    if (canonical.contains('throttle rate')) {
      return isLightMode ? const Color(0xFF0D9488) : const Color(0xFF2DD4BF);
    }
    if (canonical.contains('tps') || canonical.contains('throttle') || canonical.contains('delta')) {
      return _current.success;
    }

    // Speed & Wheels
    if (canonical.contains('wheel speed diff')) {
      return isLightMode ? const Color(0xFF0284C7) : const Color(0xFF38BDF8);
    }
    if (canonical.contains('left wheel') || canonical.contains('wheel speed fl')) {
      return isLightMode ? const Color(0xFF0891B2) : const Color(0xFF22D3EE);
    }
    if (canonical.contains('right wheel') || canonical.contains('wheel speed fr')) {
      return isLightMode ? const Color(0xFF2563EB) : const Color(0xFF60A5FA);
    }
    if (canonical.contains('gps speed')) {
      return isLightMode ? const Color(0xFF0EA5E9) : const Color(0xFF7DD3FC);
    }
    if (canonical.contains('speed')) {
      return _current.primaryAccent;
    }

    // Engine & Drivetrain
    if (canonical.contains('gear')) {
      return isLightMode ? const Color(0xFF9333EA) : const Color(0xFFC084FC);
    }
    if (canonical.contains('coolant') || canonical.contains('ect')) {
      return isLightMode ? const Color(0xFFE11D48) : const Color(0xFFFB7185);
    }
    if (canonical.contains('rpm')) {
      return _current.secondaryAccent;
    }

    // Electrical
    if (canonical.contains('voltage drop')) {
      return isLightMode ? const Color(0xFFD97706) : const Color(0xFFFB923C);
    }
    if (canonical.contains('battery') || canonical.contains('volt')) {
      return _current.warning;
    }

    // IMU & Vehicle Dynamics (memorable distinct colors matching Cockpit dials)
    if (canonical.contains('pitch')) {
      return isLightMode ? const Color(0xFF0D9488) : const Color(0xFF2DD4BF);
    }
    if (canonical.contains('roll')) {
      return isLightMode ? const Color(0xFFE11D48) : const Color(0xFFFB7185);
    }
    if (canonical.contains('yaw')) {
      return isLightMode ? const Color(0xFF4F46E5) : const Color(0xFF818CF8);
    }
    if (canonical.contains('lateral')) {
      return isLightMode ? const Color(0xFFD97706) : const Color(0xFFFBBF24);
    }
    if (canonical.contains('longitudinal jerk')) {
      return isLightMode ? const Color(0xFFDB2777) : const Color(0xFFF472B6);
    }
    if (canonical.contains('longitudinal')) {
      return isLightMode ? const Color(0xFF0284C7) : const Color(0xFF38BDF8);
    }
    if (canonical.contains('vertical')) {
      return isLightMode ? const Color(0xFF7C3AED) : const Color(0xFFA78BFA);
    }
    if (canonical.contains('total g')) {
      return isLightMode ? const Color(0xFF65A30D) : const Color(0xFFA3E635);
    }

    // Deterministic fallback keyed by canonical displayName so aliases still match.
    final palette = isLightMode
        ? const [
            Color(0xFF0284C7),
            Color(0xFF059669),
            Color(0xFF7C3AED),
            Color(0xFFD97706),
            Color(0xFFDC2626),
            Color(0xFF0891B2),
            Color(0xFF4F46E5),
            Color(0xFFDB2777),
          ]
        : <Color>[
            ..._current.chartPalette,
            const Color(0xFF2DD4BF),
            const Color(0xFFF472B6),
            const Color(0xFF818CF8),
            const Color(0xFFFB923C),
          ];
    final key = param.displayName.toLowerCase();
    int hash = 2166136261;
    for (final unit in key.codeUnits) {
      hash ^= unit;
      hash = (hash * 16777619) & 0x7FFFFFFF;
    }
    return palette[hash % palette.length];
  }

  /// Backward-compatible alias for [channelColor]. [indexHint] is intentionally
  /// ignored so a parameter's color stays consistent everywhere in the app.
  static Color chartColorForChannel(String channelName, {int? indexHint}) =>
      channelColor(channelName);
}
