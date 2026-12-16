import 'package:flutter/material.dart';

/// Curated motorsport color palettes + harmonized telemetry trace colors.
class ArionThemePreset {
  final String id;
  final String name;
  final String subtitle;
  final bool isLight;
  final Color background;
  final Color backgroundGradientEnd;
  final Color panel;
  final Color elevatedPanel;
  final Color border;
  final Color primaryAccent;
  final Color secondaryAccent;
  final Color primaryAccentText;
  final Color success;
  final Color warning;
  final Color danger;
  final Color textPrimary;
  final Color textSecondary;
  final Color textMuted;
  final Color gridLine;
  final Color chatBubble;
  final List<Color> chartPalette;

  const ArionThemePreset({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.isLight,
    required this.background,
    required this.backgroundGradientEnd,
    required this.panel,
    required this.elevatedPanel,
    required this.border,
    required this.primaryAccent,
    required this.secondaryAccent,
    required this.primaryAccentText,
    required this.success,
    required this.warning,
    required this.danger,
    required this.textPrimary,
    required this.textSecondary,
    required this.textMuted,
    required this.gridLine,
    required this.chatBubble,
    required this.chartPalette,
  });
}

class ArionThemes {
  static const String defaultThemeId = 'cyber_pitwall';
  static const String lightThemeId = 'paddock_daylight';

  static const List<ArionThemePreset> presets = [
    ArionThemePreset(
      id: 'cyber_pitwall',
      name: 'Cyber Pitwall',
      subtitle: 'Midnight stealth · Electric cyan & violet',
      isLight: false,
      background: Color(0xFF060911),
      backgroundGradientEnd: Color(0xFF10192D),
      panel: Color(0xFF0B111E),
      elevatedPanel: Color(0xFF121B2E),
      border: Color(0xFF1E2D45),
      primaryAccent: Color(0xFF00E5FF),
      secondaryAccent: Color(0xFF8B5CF6),
      primaryAccentText: Color(0xFF031018),
      success: Color(0xFF10E59B),
      warning: Color(0xFFFBBF24),
      danger: Color(0xFFFF4D6D),
      textPrimary: Color(0xFFF1F5F9),
      textSecondary: Color(0xFFC2D0E3),
      textMuted: Color(0xFF6B809E),
      gridLine: Color(0xFF152033),
      chatBubble: Color(0xFF141F35),
      chartPalette: [
        Color(0xFF00E5FF),
        Color(0xFF10E59B),
        Color(0xFF8B5CF6),
        Color(0xFFFBBF24),
        Color(0xFFFF4D6D),
        Color(0xFF38BDF8),
      ],
    ),
    ArionThemePreset(
      id: 'mclaren_papaya',
      name: 'Papaya Telemetry',
      subtitle: 'Carbon matte · Papaya orange & sky',
      isLight: false,
      background: Color(0xFF09090C),
      backgroundGradientEnd: Color(0xFF1C130D),
      panel: Color(0xFF111116),
      elevatedPanel: Color(0xFF1A1A22),
      border: Color(0xFF2B2B36),
      primaryAccent: Color(0xFFFF8000),
      secondaryAccent: Color(0xFF38BDF8),
      primaryAccentText: Color(0xFF140800),
      success: Color(0xFF22D38B),
      warning: Color(0xFFFACC15),
      danger: Color(0xFFFF4554),
      textPrimary: Color(0xFFF8FAFC),
      textSecondary: Color(0xFFD0D3DC),
      textMuted: Color(0xFF828698),
      gridLine: Color(0xFF1D1D26),
      chatBubble: Color(0xFF1C1B22),
      chartPalette: [
        Color(0xFFFF8000),
        Color(0xFF38BDF8),
        Color(0xFF22D38B),
        Color(0xFFFACC15),
        Color(0xFFFF4554),
        Color(0xFFA78BFA),
      ],
    ),
    ArionThemePreset(
      id: 'ferrari_rosso',
      name: 'Corsa Rosso',
      subtitle: 'Pitch carbon · Racing scarlet & gold',
      isLight: false,
      background: Color(0xFF0B0708),
      backgroundGradientEnd: Color(0xFF240D13),
      panel: Color(0xFF140C0F),
      elevatedPanel: Color(0xFF1F1318),
      border: Color(0xFF362028),
      primaryAccent: Color(0xFFFF2442),
      secondaryAccent: Color(0xFFFBBF24),
      primaryAccentText: Color(0xFFFFFFFF),
      success: Color(0xFF10E59B),
      warning: Color(0xFFFBBF24),
      danger: Color(0xFFFF4D5E),
      textPrimary: Color(0xFFFAF5F6),
      textSecondary: Color(0xFFD9C7CC),
      textMuted: Color(0xFF987A84),
      gridLine: Color(0xFF24151B),
      chatBubble: Color(0xFF221419),
      chartPalette: [
        Color(0xFFFF2442),
        Color(0xFFFBBF24),
        Color(0xFF38BDF8),
        Color(0xFF10E59B),
        Color(0xFFFB7185),
        Color(0xFFE2E8F0),
      ],
    ),
    ArionThemePreset(
      id: 'aston_racing',
      name: 'British Apex',
      subtitle: 'Paddock emerald · Hyper lime & mint',
      isLight: false,
      background: Color(0xFF040E0C),
      backgroundGradientEnd: Color(0xFF0B241E),
      panel: Color(0xFF091714),
      elevatedPanel: Color(0xFF0F241F),
      border: Color(0xFF1A3A33),
      primaryAccent: Color(0xFFB8FF00),
      secondaryAccent: Color(0xFF00E5A3),
      primaryAccentText: Color(0xFF071202),
      success: Color(0xFF00E5A3),
      warning: Color(0xFFFACC15),
      danger: Color(0xFFFF4D6A),
      textPrimary: Color(0xFFF0FAF7),
      textSecondary: Color(0xFFBCD9D0),
      textMuted: Color(0xFF6B9488),
      gridLine: Color(0xFF122B25),
      chatBubble: Color(0xFF112923),
      chartPalette: [
        Color(0xFF00E5A3),
        Color(0xFFB8FF00),
        Color(0xFF38BDF8),
        Color(0xFFFACC15),
        Color(0xFFFF4D6A),
        Color(0xFF34D399),
      ],
    ),
    ArionThemePreset(
      id: 'redbull_midnight',
      name: 'Midnight Aero',
      subtitle: 'Deep navy · Cobalt blue & crimson',
      isLight: false,
      background: Color(0xFF050816),
      backgroundGradientEnd: Color(0xFF121B3D),
      panel: Color(0xFF0A1024),
      elevatedPanel: Color(0xFF111936),
      border: Color(0xFF202D54),
      primaryAccent: Color(0xFF4C8EFF),
      secondaryAccent: Color(0xFFFF3366),
      primaryAccentText: Color(0xFFFFFFFF),
      success: Color(0xFF10E59B),
      warning: Color(0xFFFACC15),
      danger: Color(0xFFFF3366),
      textPrimary: Color(0xFFF3F6FF),
      textSecondary: Color(0xFFC2CEE8),
      textMuted: Color(0xFF7082B0),
      gridLine: Color(0xFF162040),
      chatBubble: Color(0xFF141D3B),
      chartPalette: [
        Color(0xFF4C8EFF),
        Color(0xFFFF3366),
        Color(0xFFFACC15),
        Color(0xFF10E59B),
        Color(0xFF38BDF8),
        Color(0xFFC084FC),
      ],
    ),
    ArionThemePreset(
      id: 'porsche_weissach',
      name: 'Weissach Titanium',
      subtitle: 'Brushed graphite · Acid lime & ice',
      isLight: false,
      background: Color(0xFF090A0C),
      backgroundGradientEnd: Color(0xFF181C22),
      panel: Color(0xFF111317),
      elevatedPanel: Color(0xFF191C22),
      border: Color(0xFF2A2E38),
      primaryAccent: Color(0xFFC8FF00),
      secondaryAccent: Color(0xFF60A5FA),
      primaryAccentText: Color(0xFF0A0F00),
      success: Color(0xFF22E58B),
      warning: Color(0xFFFBBF24),
      danger: Color(0xFFFF4D5A),
      textPrimary: Color(0xFFF5F7FA),
      textSecondary: Color(0xFFC9CFD8),
      textMuted: Color(0xFF7D8594),
      gridLine: Color(0xFF1C2028),
      chatBubble: Color(0xFF1A1E26),
      chartPalette: [
        Color(0xFFC8FF00),
        Color(0xFF60A5FA),
        Color(0xFF22E58B),
        Color(0xFFFBBF24),
        Color(0xFFFF4D5A),
        Color(0xFFA78BFA),
      ],
    ),
    ArionThemePreset(
      id: 'synthwave_stint',
      name: 'Night Stint',
      subtitle: 'Cosmos dark · Neon rose & aqua',
      isLight: false,
      background: Color(0xFF090512),
      backgroundGradientEnd: Color(0xFF1F0E33),
      panel: Color(0xFF110A20),
      elevatedPanel: Color(0xFF1A1030),
      border: Color(0xFF322056),
      primaryAccent: Color(0xFFFF2E93),
      secondaryAccent: Color(0xFF00F5D4),
      primaryAccentText: Color(0xFFFFFFFF),
      success: Color(0xFF00F5D4),
      warning: Color(0xFFFFD166),
      danger: Color(0xFFFF4D6D),
      textPrimary: Color(0xFFFAF5FF),
      textSecondary: Color(0xFFD6C8EC),
      textMuted: Color(0xFF8C74B2),
      gridLine: Color(0xFF20143A),
      chatBubble: Color(0xFF1E1238),
      chartPalette: [
        Color(0xFF00F5D4),
        Color(0xFFFF2E93),
        Color(0xFFFFD166),
        Color(0xFFA78BFA),
        Color(0xFF38BDF8),
        Color(0xFFFB7185),
      ],
    ),
    ArionThemePreset(
      id: 'paddock_daylight',
      name: 'Paddock Daylight',
      subtitle: 'Sunlight clean · Cobalt & emerald',
      isLight: true,
      background: Color(0xFFF2F5FA),
      backgroundGradientEnd: Color(0xFFE4EAF3),
      panel: Color(0xFFFFFFFF),
      elevatedPanel: Color(0xFFF8FAFC),
      border: Color(0xFFD6DFEB),
      primaryAccent: Color(0xFF0284C7),
      secondaryAccent: Color(0xFF7C3AED),
      primaryAccentText: Color(0xFFFFFFFF),
      success: Color(0xFF059669),
      warning: Color(0xFFD97706),
      danger: Color(0xFFDC2626),
      textPrimary: Color(0xFF0F172A),
      textSecondary: Color(0xFF334155),
      textMuted: Color(0xFF64748B),
      gridLine: Color(0xFFE6ECF4),
      chatBubble: Color(0xFFF1F5F9),
      chartPalette: [
        Color(0xFF0284C7),
        Color(0xFF059669),
        Color(0xFF7C3AED),
        Color(0xFFD97706),
        Color(0xFFDC2626),
        Color(0xFF0891B2),
      ],
    ),
  ];

  static ArionThemePreset byId(String id) {
    // Map old preset IDs gracefully so existing saved preferences upgrade cleanly.
    const legacyAliases = {
      'arion_cyan': 'cyber_pitwall',
      'pitwall_carbon': 'mclaren_papaya',
      'scuderia_crimson': 'ferrari_rosso',
      'night_apex': 'porsche_weissach',
      'monza_emerald': 'aston_racing',
      'trackside_daylight': 'paddock_daylight',
    };
    final resolvedId = legacyAliases[id] ?? id;
    for (final preset in presets) {
      if (preset.id == resolvedId) return preset;
    }
    return presets.first;
  }
}
