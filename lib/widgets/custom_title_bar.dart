import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:window_manager/window_manager.dart';
import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';

class CustomTitleBar extends StatefulWidget {
  const CustomTitleBar({super.key});

  @override
  State<CustomTitleBar> createState() => _CustomTitleBarState();
}

class _CustomTitleBarState extends State<CustomTitleBar> with WindowListener {
  bool _isMaximized = false;

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    _checkMaximizeState();
  }

  @override
  void dispose() {
    windowManager.removeListener(this);
    super.dispose();
  }

  Future<void> _checkMaximizeState() async {
    final bool isMaximized = await windowManager.isMaximized();
    if (mounted) {
      setState(() => _isMaximized = isMaximized);
    }
  }

  @override
  void onWindowMaximize() {
    if (mounted) setState(() => _isMaximized = true);
  }

  @override
  void onWindowUnmaximize() {
    if (mounted) setState(() => _isMaximized = false);
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, ({String themeId, String filename, int samples, double rate})>(
      selector: (_, p) => (
        themeId: p.selectedThemeId,
        filename: p.loadedFileName,
        samples: p.sampleCount,
        rate: p.sampleRate,
      ),
      builder: (context, s, _) {
        final accent = RacingTheme.primaryAccent;
        return AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          height: 34,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [
                RacingTheme.background,
                RacingTheme.panel,
                RacingTheme.background,
              ],
            ),
            border: Border(
              bottom: BorderSide(color: RacingTheme.border.withValues(alpha: 0.7), width: 1),
            ),
          ),
          child: Row(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: accent,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(color: accent.withValues(alpha: 0.65), blurRadius: 7),
                        ],
                      ),
                    ),
                    const SizedBox(width: 9),
                    Text(
                      'TEAM ARION',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                            color: RacingTheme.textSecondary,
                            fontWeight: FontWeight.w700,
                            fontSize: 11,
                            letterSpacing: 1.4,
                          ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            accent.withValues(alpha: 0.22),
                            RacingTheme.secondaryAccent.withValues(alpha: 0.14),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(5),
                        border: Border.all(color: accent.withValues(alpha: 0.5)),
                      ),
                      child: Text(
                        'AR27',
                        style: TextStyle(
                          color: accent,
                          fontSize: 10,
                          fontFamily: 'JetBrains Mono',
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onPanStart: (_) => windowManager.startDragging(),
                  onDoubleTap: () async {
                    if (await windowManager.isMaximized()) {
                      windowManager.unmaximize();
                    } else {
                      windowManager.maximize();
                    }
                  },
                  child: Center(
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      child: s.samples > 0
                          ? Container(
                              key: ValueKey(s.filename),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                              decoration: BoxDecoration(
                                color: RacingTheme.elevatedPanel.withValues(alpha: 0.75),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: RacingTheme.border.withValues(alpha: 0.65)),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Container(
                                    width: 5,
                                    height: 5,
                                    decoration: BoxDecoration(
                                      color: RacingTheme.success,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    '${s.filename}  ·  ${s.rate.toStringAsFixed(0)} Hz',
                                    style: TextStyle(
                                      color: RacingTheme.textMuted,
                                      fontSize: 10.5,
                                      fontFamily: 'JetBrains Mono',
                                    ),
                                  ),
                                ],
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _WindowControlButton(
                    icon: Icons.remove_rounded,
                    onPressed: () => windowManager.minimize(),
                  ),
                  _WindowControlButton(
                    icon: _isMaximized ? Icons.filter_none_rounded : Icons.crop_square_rounded,
                    onPressed: () async {
                      if (await windowManager.isMaximized()) {
                        windowManager.unmaximize();
                      } else {
                        windowManager.maximize();
                      }
                    },
                  ),
                  _WindowControlButton(
                    icon: Icons.close_rounded,
                    isClose: true,
                    onPressed: () => windowManager.close(),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}

class _WindowControlButton extends StatefulWidget {
  final IconData icon;
  final VoidCallback onPressed;
  final bool isClose;

  const _WindowControlButton({
    required this.icon,
    required this.onPressed,
    this.isClose = false,
  });

  @override
  State<_WindowControlButton> createState() => _WindowControlButtonState();
}

class _WindowControlButtonState extends State<_WindowControlButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          width: 44,
          height: 34,
          decoration: BoxDecoration(
            color: _isHovered
                ? (widget.isClose ? const Color(0xFFE81123) : RacingTheme.elevatedPanel)
                : Colors.transparent,
          ),
          child: Icon(
            widget.icon,
            size: 15,
            color: _isHovered
                ? (widget.isClose ? Colors.white : RacingTheme.textPrimary)
                : RacingTheme.textSecondary,
          ),
        ),
      ),
    );
  }
}
