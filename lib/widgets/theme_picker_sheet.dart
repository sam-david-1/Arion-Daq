import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/daq_provider.dart';
import '../theme/arion_themes.dart';
import '../theme/racing_theme.dart';

/// Opens a visual motorsport theme picker dialog (desktop) or bottom sheet (mobile).
void showArionThemePicker(BuildContext context, {bool asSheet = false}) {
  if (asSheet) {
    showModalBottomSheet(
      context: context,
      backgroundColor: RacingTheme.panel,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: RacingTheme.border),
      ),
      builder: (_) => const Padding(
        padding: EdgeInsets.all(20),
        child: _ThemePickerGrid(isSheet: true),
      ),
    );
    return;
  }

  showDialog(
    context: context,
    builder: (_) => Dialog(
      backgroundColor: RacingTheme.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: RacingTheme.border),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780, maxHeight: 540),
        child: const Padding(
          padding: EdgeInsets.all(24),
          child: _ThemePickerGrid(isSheet: false),
        ),
      ),
    ),
  );
}

class _ThemePickerGrid extends StatelessWidget {
  final bool isSheet;
  const _ThemePickerGrid({required this.isSheet});

  @override
  Widget build(BuildContext context) {
    return Consumer<DaqProvider>(
      builder: (context, provider, _) {
        final activeId = provider.currentTheme.id;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: RacingTheme.primaryAccent.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(Icons.palette_outlined, color: RacingTheme.primaryAccent, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'COCKPIT THEME STUDIO',
                        style: TextStyle(
                          color: RacingTheme.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 1.1,
                        ),
                      ),
                      Text(
                        'Updates the dashboard chrome, glow accents, and telemetry trace palette',
                        style: TextStyle(color: RacingTheme.textMuted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close, color: RacingTheme.textMuted),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Flexible(
              child: GridView.builder(
                shrinkWrap: true,
                itemCount: ArionThemes.presets.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: isSheet ? 2 : 4,
                  childAspectRatio: isSheet ? 1.35 : 1.38,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                ),
                itemBuilder: (context, idx) {
                  final preset = ArionThemes.presets[idx];
                  return _ThemeSwatchCard(
                    preset: preset,
                    selected: preset.id == activeId,
                    onTap: () => provider.setTheme(preset.id),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class ArionThemeSelectorRow extends StatelessWidget {
  const ArionThemeSelectorRow({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<DaqProvider>(
      builder: (context, provider, _) {
        final activeId = provider.currentTheme.id;
        return SizedBox(
          height: 132,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: ArionThemes.presets.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, idx) {
              final preset = ArionThemes.presets[idx];
              return SizedBox(
                width: 196,
                child: _ThemeSwatchCard(
                  preset: preset,
                  selected: preset.id == activeId,
                  onTap: () => provider.setTheme(preset.id),
                ),
              );
            },
          ),
        );
      },
    );
  }
}

class _ThemeSwatchCard extends StatefulWidget {
  final ArionThemePreset preset;
  final bool selected;
  final VoidCallback onTap;

  const _ThemeSwatchCard({
    required this.preset,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_ThemeSwatchCard> createState() => _ThemeSwatchCardState();
}

class _ThemeSwatchCardState extends State<_ThemeSwatchCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.preset;
    final selected = widget.selected;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [p.panel, p.backgroundGradientEnd],
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? p.primaryAccent : (_hovered ? p.primaryAccent.withValues(alpha: 0.5) : p.border),
              width: selected ? 2.0 : 1.0,
            ),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: p.primaryAccent.withValues(alpha: 0.28),
                      blurRadius: 16,
                      spreadRadius: 1,
                    ),
                  ]
                : [],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _dot(p.primaryAccent),
                  const SizedBox(width: 5),
                  _dot(p.secondaryAccent),
                  const SizedBox(width: 5),
                  _dot(p.success),
                  const Spacer(),
                  if (selected)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: p.primaryAccent,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        'ACTIVE',
                        style: TextStyle(color: p.primaryAccentText, fontSize: 9, fontWeight: FontWeight.bold),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: p.border.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        p.isLight ? 'LIGHT' : 'DARK',
                        style: TextStyle(color: p.textMuted, fontSize: 9, fontWeight: FontWeight.bold),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              // Live mini telemetry curve preview inside the swatch card
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: p.background.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.border.withValues(alpha: 0.6)),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  child: CustomPaint(
                    painter: _MiniTracePainter(
                      primary: p.primaryAccent,
                      secondary: p.secondaryAccent,
                      grid: p.gridLine,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                p.name,
                style: TextStyle(color: p.textPrimary, fontWeight: FontWeight.bold, fontSize: 13),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                p.subtitle,
                style: TextStyle(color: p.textMuted, fontSize: 10),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dot(Color color) {
    return Container(width: 9, height: 9, decoration: BoxDecoration(color: color, shape: BoxShape.circle));
  }
}

class _MiniTracePainter extends CustomPainter {
  final Color primary;
  final Color secondary;
  final Color grid;

  _MiniTracePainter({required this.primary, required this.secondary, required this.grid});

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 0.8;
    canvas.drawLine(Offset(0, size.height * 0.5), Offset(size.width, size.height * 0.5), gridPaint);

    final path1 = Path();
    final path2 = Path();
    const steps = 24;
    for (int i = 0; i <= steps; i++) {
      final t = i / steps;
      final x = t * size.width;
      final y1 = size.height * (0.52 - 0.34 * math.sin(t * math.pi * 2.4) - 0.1 * math.cos(t * math.pi * 5));
      final y2 = size.height * (0.58 + 0.25 * math.cos(t * math.pi * 2.0));
      if (i == 0) {
        path1.moveTo(x, y1);
        path2.moveTo(x, y2);
      } else {
        path1.lineTo(x, y1);
        path2.lineTo(x, y2);
      }
    }

    canvas.drawPath(
      path2,
      Paint()
        ..color = secondary.withValues(alpha: 0.7)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawPath(
      path1,
      Paint()
        ..color = primary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _MiniTracePainter oldDelegate) =>
      oldDelegate.primary != primary || oldDelegate.secondary != secondary;
}
