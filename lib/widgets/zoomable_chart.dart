import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';

class ZoomableChart extends StatefulWidget {
  final double originalMinX;
  final double originalMaxX;
  final String channelName;
  final Color? accentColor;
  final String? statsText;
  final bool isSmoothed;
  final double? sampleRateHz;
  final bool defaultZoomed;
  final Widget Function(BuildContext context, double minX, double maxX) builder;

  const ZoomableChart({
    super.key,
    required this.originalMinX,
    required this.originalMaxX,
    required this.channelName,
    this.accentColor,
    this.statsText,
    this.isSmoothed = false,
    this.sampleRateHz,
    this.defaultZoomed = true,
    required this.builder,
  });

  /// Computes a comfortable initial time span (ms) so telemetry waves render
  /// clearly instead of squishing thousands of points into one card.
  static double computeDefaultSpanMs({
    required double fullSpanMs,
    double? sampleRateHz,
    bool defaultZoomed = true,
  }) {
    if (!defaultZoomed || fullSpanMs <= 0) return fullSpanMs;
    final double targetMs = (sampleRateHz != null && sampleRateHz > 0)
        ? ((95.0 / sampleRateHz) * 1000.0).clamp(3800.0, 9000.0)
        : 6500.0;
    if (fullSpanMs <= targetMs * 1.15) return fullSpanMs;
    return targetMs;
  }

  @override
  State<ZoomableChart> createState() => _ZoomableChartState();
}

class _ZoomableChartState extends State<ZoomableChart>
    with SingleTickerProviderStateMixin {
  late double _minX;
  late double _maxX;
  double _pinchStartMinX = 0;
  double _pinchStartMaxX = 0;
  double _pinchFocalRatio = 0.5;
  bool _isHovering = false;
  bool _followPlayhead = true;

  DaqProvider? _provider;
  int _lastObservedPlayhead = -1;

  late final AnimationController _animCtrl;
  double _animFromMinX = 0;
  double _animFromMaxX = 0;
  double _animToMinX = 0;
  double _animToMaxX = 0;

  double get _fullSpan =>
      (widget.originalMaxX - widget.originalMinX).clamp(1.0, double.infinity);
  double get _minSpan => (_fullSpan < 500.0 ? _fullSpan : 500.0);

  double get _defaultDetailSpan {
    final rate = widget.sampleRateHz ?? _provider?.sampleRate;
    return ZoomableChart.computeDefaultSpanMs(
      fullSpanMs: _fullSpan,
      sampleRateHz: rate,
      defaultZoomed: widget.defaultZoomed,
    );
  }

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(_onAnimTick);

    try {
      _provider = Provider.of<DaqProvider>(context, listen: false);
      _lastObservedPlayhead = _provider!.currentTimestampMs;
      _provider!.playbackTimeNotifier.addListener(_onPlaybackTick);
    } catch (_) {
      _provider = null;
    }

    _resetToDefaultWindow(notify: false);
  }

  @override
  void didUpdateWidget(ZoomableChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.originalMaxX != widget.originalMaxX ||
        oldWidget.originalMinX != widget.originalMinX) {
      _animCtrl.stop();
      _followPlayhead = true;
      _resetToDefaultWindow(notify: false);
    }
  }

  @override
  void dispose() {
    _provider?.playbackTimeNotifier.removeListener(_onPlaybackTick);
    _animCtrl.dispose();
    super.dispose();
  }

  void _onAnimTick() {
    final t = Curves.easeOutCubic.transform(_animCtrl.value);
    setState(() {
      _minX = _animFromMinX + (_animToMinX - _animFromMinX) * t;
      _maxX = _animFromMaxX + (_animToMaxX - _animFromMaxX) * t;
      _clampWindow();
    });
  }

  void _onPlaybackTick() {
    if (!mounted || _provider == null) return;
    final playhead = _provider!.playbackTimeNotifier.value;
    if (playhead == _lastObservedPlayhead) return;
    _lastObservedPlayhead = playhead;

    if (!_followPlayhead) return;
    final span = (_maxX - _minX).clamp(_minSpan, _fullSpan);
    if (span >= _fullSpan - 1.0) return;

    final double target = playhead.toDouble().clamp(widget.originalMinX, widget.originalMaxX);
    if (target < _minX + span * 0.08 || target > _maxX - span * 0.08) {
      _animCtrl.stop();
      final double anchorRatio = _provider!.isPlaying ? 0.22 : 0.5;
      setState(() {
        _minX = target - span * anchorRatio;
        _maxX = _minX + span;
        _clampWindow();
      });
    }
  }

  void _resetToDefaultWindow({bool notify = true}) {
    final span = _defaultDetailSpan.clamp(_minSpan, _fullSpan);
    final double playhead = (_provider?.currentTimestampMs.toDouble() ?? widget.originalMinX)
        .clamp(widget.originalMinX, widget.originalMaxX);

    double newMin;
    double newMax;
    if (playhead <= widget.originalMinX + span * 0.5) {
      newMin = widget.originalMinX;
      newMax = widget.originalMinX + span;
    } else {
      newMin = playhead - span * 0.5;
      newMax = newMin + span;
    }

    _minX = newMin;
    _maxX = newMax;
    _clampWindow();
    _followPlayhead = true;
    if (notify && mounted) setState(() {});
  }

  (double, double) _clampedPair(double minX, double maxX) {
    final span = (maxX - minX).clamp(_minSpan, _fullSpan);
    double a = minX;
    double b = a + span;
    if (a < widget.originalMinX) {
      a = widget.originalMinX;
      b = a + span;
    }
    if (b > widget.originalMaxX) {
      b = widget.originalMaxX;
      a = b - span;
    }
    a = a.clamp(widget.originalMinX, widget.originalMaxX);
    b = b.clamp(widget.originalMinX, widget.originalMaxX);
    return (a, b);
  }

  void _clampWindow() {
    final (a, b) = _clampedPair(_minX, _maxX);
    _minX = a;
    _maxX = b;
  }

  void _animateWindowTo(double targetMinX, double targetMaxX) {
    final (a, b) = _clampedPair(targetMinX, targetMaxX);
    _animFromMinX = _minX;
    _animFromMaxX = _maxX;
    _animToMinX = a;
    _animToMaxX = b;
    _animCtrl.forward(from: 0);
  }

  void _askAi(BuildContext context) {
    final provider = _provider ?? Provider.of<DaqProvider>(context, listen: false);
    provider.setAiSidebarMode(true);
    provider.askAi('Analyze the ${widget.channelName} channel specifically for this session.');
  }

  void _applyZoom(double zoomFactor, double? focalX, {bool animate = false}) {
    final double range = (_maxX - _minX).clamp(_minSpan, _fullSpan);
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    double percentX = 0.5;
    if (box != null && focalX != null && box.size.width > 0) {
      percentX = (focalX / box.size.width).clamp(0.0, 1.0);
    }
    final double center = _minX + (range * percentX);
    final double newRange = (range * (1.0 - zoomFactor)).clamp(_minSpan, _fullSpan);
    final double targetMin = center - (newRange * percentX);
    final double targetMax = center + (newRange * (1.0 - percentX));

    if (animate) {
      _animateWindowTo(targetMin, targetMax);
    } else {
      _animCtrl.stop();
      setState(() {
        _minX = targetMin;
        _maxX = targetMax;
        _clampWindow();
      });
    }
  }

  void _toggleDetailOrFull() {
    final bool isFull = (_maxX - _minX) >= (_fullSpan - 10.0);
    if (isFull) {
      final span = _defaultDetailSpan.clamp(_minSpan, _fullSpan);
      final double focus = (_provider?.currentTimestampMs.toDouble() ?? widget.originalMinX)
          .clamp(widget.originalMinX, widget.originalMaxX);
      final double minT = (focus <= widget.originalMinX + span * 0.5)
          ? widget.originalMinX
          : focus - span * 0.5;
      _followPlayhead = true;
      _animateWindowTo(minT, minT + span);
    } else {
      _animateWindowTo(widget.originalMinX, widget.originalMaxX);
    }
  }

  void _panByPixels(double deltaPx) {
    final bool isZoomed = (_maxX - _minX) < (_fullSpan - 1.0);
    if (!isZoomed) return;
    _animCtrl.stop();
    _followPlayhead = false;
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    final double width = (box != null && box.size.width > 0) ? box.size.width : 800.0;
    final double range = _maxX - _minX;
    final double deltaMs = -deltaPx * (range / width);
    setState(() {
      _minX += deltaMs;
      _maxX += deltaMs;
      _clampWindow();
    });
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent) {
      final bool ctrlOrShift = HardwareKeyboard.instance.isControlPressed ||
          HardwareKeyboard.instance.isShiftPressed;

      // Touchpad two-finger horizontal swipe pans along time when zoomed in.
      if (!ctrlOrShift &&
          event.scrollDelta.dx.abs() > event.scrollDelta.dy.abs() &&
          event.scrollDelta.dx != 0) {
        final bool isZoomed = (_maxX - _minX) < (_fullSpan - 1.0);
        if (!isZoomed) return;
        GestureBinding.instance.pointerSignalResolver.register(event, (e) {
          if (e is PointerScrollEvent) {
            _panByPixels(-e.scrollDelta.dx);
          }
        });
        return;
      }

      // Ctrl + Scroll (or Shift + Scroll) zooms around the cursor.
      if (ctrlOrShift && event.scrollDelta.dy != 0) {
        GestureBinding.instance.pointerSignalResolver.register(event, (e) {
          if (e is PointerScrollEvent) {
            final double zoomFactor = e.scrollDelta.dy < 0 ? 0.18 : -0.18;
            _applyZoom(zoomFactor, e.localPosition.dx);
          }
        });
      }
    } else if (event is PointerScaleEvent) {
      GestureBinding.instance.pointerSignalResolver.register(event, (e) {
        if (e is PointerScaleEvent && e.scale != 1.0) {
          final double zoomFactor = (1.0 - (1.0 / e.scale)).clamp(-0.5, 0.5);
          _applyZoom(zoomFactor, e.localPosition.dx);
        }
      });
    }
  }

  void _handlePanZoomStart(PointerPanZoomStartEvent event) {
    _animCtrl.stop();
    _pinchStartMinX = _minX;
    _pinchStartMaxX = _maxX;
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    if (box != null && box.size.width > 0) {
      _pinchFocalRatio = (event.localPosition.dx / box.size.width).clamp(0.0, 1.0);
    } else {
      _pinchFocalRatio = 0.5;
    }
  }

  void _handlePanZoomUpdate(PointerPanZoomUpdateEvent event) {
    final RenderBox? box = context.findRenderObject() as RenderBox?;
    final double width = (box != null && box.size.width > 0) ? box.size.width : 800.0;

    setState(() {
      if ((event.scale - 1.0).abs() > 0.002) {
        final double startRange = (_pinchStartMaxX - _pinchStartMinX).clamp(_minSpan, _fullSpan);
        final double anchor = _pinchStartMinX + startRange * _pinchFocalRatio;
        final double newRange = (startRange / event.scale).clamp(_minSpan, _fullSpan);
        _minX = anchor - newRange * _pinchFocalRatio;
        _maxX = anchor + newRange * (1.0 - _pinchFocalRatio);
      }
      if (event.localPanDelta.dx.abs() > 0.1) {
        _followPlayhead = false;
        final double range = _maxX - _minX;
        final double deltaMs = -event.localPanDelta.dx * (range / width);
        _minX += deltaMs;
        _maxX += deltaMs;
      }
      _clampWindow();
    });
  }

  void _handlePointerMove(PointerMoveEvent event) {
    final bool isZoomed = (_maxX - _minX) < (_fullSpan - 1.0);
    if (event.buttons == kPrimaryMouseButton &&
        (isZoomed || HardwareKeyboard.instance.isShiftPressed)) {
      if (event.localDelta.dx.abs() > event.localDelta.dy.abs() * 0.65 &&
          event.localDelta.dx.abs() > 0.25) {
        _panByPixels(event.localDelta.dx);
      }
    }
  }

  void _scrubOverviewFraction(double fraction) {
    _animCtrl.stop();
    _followPlayhead = false;
    final span = (_maxX - _minX).clamp(_minSpan, _fullSpan);
    final center = widget.originalMinX + fraction.clamp(0.0, 1.0) * _fullSpan;
    setState(() {
      _minX = center - span * 0.5;
      _maxX = center + span * 0.5;
      _clampWindow();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isZoomed =
        _minX > widget.originalMinX + 1.0 || _maxX < widget.originalMaxX - 1.0;
    final accent = widget.accentColor ?? RacingTheme.primaryAccent;
    final double spanSecNum = (_maxX - _minX) / 1000.0;
    final String spanLabel = isZoomed ? '${spanSecNum.toStringAsFixed(1)}s' : 'FULL';

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isCompact = constraints.maxWidth < 460;
        final bool showHint = constraints.maxWidth >= 560 && _isHovering;

        return AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: _isHovering ? accent.withValues(alpha: 0.42) : RacingTheme.border,
              width: 1.0,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header Row 1: Dot + Channel Name (never squished/overflowing) + Controls
                Container(
                  padding: EdgeInsets.fromLTRB(isCompact ? 10 : 14, 9, isCompact ? 8 : 12, widget.statsText != null || widget.isSmoothed ? 4 : 8),
                  color: RacingTheme.panel,
                  child: Row(
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: accent,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: accent.withValues(alpha: 0.55), blurRadius: 6)],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.channelName,
                          style: TextStyle(
                            color: RacingTheme.textPrimary,
                            fontSize: isCompact ? 12 : 13,
                            fontWeight: FontWeight.w700,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (!_followPlayhead && isZoomed && _provider != null)
                        Padding(
                          padding: const EdgeInsets.only(right: 4),
                          child: Tooltip(
                            message: 'Follow replay cursor',
                            child: InkWell(
                              onTap: () {
                                _followPlayhead = true;
                                final span = (_maxX - _minX).clamp(_minSpan, _fullSpan);
                                final target = _provider!.currentTimestampMs.toDouble();
                                _animateWindowTo(target - span * 0.5, target + span * 0.5);
                              },
                              borderRadius: BorderRadius.circular(5),
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                decoration: BoxDecoration(
                                  color: RacingTheme.elevatedPanel,
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(color: RacingTheme.border),
                                ),
                                child: Text(
                                  'SYNC',
                                  style: TextStyle(
                                    color: RacingTheme.textSecondary,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      Tooltip(
                        message: isZoomed ? 'Show full session' : 'Zoom to waveform detail',
                        child: InkWell(
                          onTap: _toggleDetailOrFull,
                          borderRadius: BorderRadius.circular(5),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              color: isZoomed
                                  ? accent.withValues(alpha: 0.14)
                                  : RacingTheme.elevatedPanel,
                              borderRadius: BorderRadius.circular(5),
                              border: Border.all(
                                color: isZoomed
                                    ? accent.withValues(alpha: 0.55)
                                    : RacingTheme.border,
                              ),
                            ),
                            child: Text(
                              spanLabel,
                              style: TextStyle(
                                color: isZoomed ? accent : RacingTheme.textSecondary,
                                fontSize: 10,
                                fontFamily: 'JetBrains Mono',
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      _HeaderIconButton(
                        icon: Icons.remove_rounded,
                        tooltip: 'Zoom out',
                        onTap: isZoomed ? () => _applyZoom(-0.45, null, animate: true) : null,
                      ),
                      const SizedBox(width: 3),
                      _HeaderIconButton(
                        icon: Icons.add_rounded,
                        tooltip: 'Zoom in',
                        onTap: (_maxX - _minX) > _minSpan + 10
                            ? () => _applyZoom(0.35, null, animate: true)
                            : null,
                      ),
                      if (!isCompact && isZoomed) ...[
                        const SizedBox(width: 3),
                        _HeaderIconButton(
                          icon: Icons.fit_screen_rounded,
                          tooltip: 'Fit entire session',
                          onTap: () => _animateWindowTo(widget.originalMinX, widget.originalMaxX),
                        ),
                      ],
                      const SizedBox(width: 5),
                      InkWell(
                        onTap: () => _askAi(context),
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: EdgeInsets.symmetric(horizontal: isCompact ? 6 : 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: RacingTheme.primaryAccent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: RacingTheme.primaryAccent.withValues(alpha: 0.6)),
                          ),
                          child: Text(
                            isCompact ? '✦ AI' : '✦ Ask AI',
                            style: TextStyle(
                              color: RacingTheme.primaryAccent,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Header Row 2: Telemetry stats + Smooth badge + Hover gesture hint
                if (widget.isSmoothed || widget.statsText != null)
                  Container(
                    padding: EdgeInsets.fromLTRB(isCompact ? 10 : 14, 0, isCompact ? 10 : 12, 7),
                    color: RacingTheme.panel,
                    child: Row(
                      children: [
                        if (widget.isSmoothed) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                            decoration: BoxDecoration(
                              color: RacingTheme.secondaryAccent.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(4),
                              border: Border.all(color: RacingTheme.secondaryAccent.withValues(alpha: 0.4)),
                            ),
                            child: Text(
                              'SMOOTH',
                              style: TextStyle(
                                color: RacingTheme.secondaryAccent,
                                fontSize: 8.5,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        Expanded(
                          child: Text(
                            widget.statsText ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: RacingTheme.textMuted,
                              fontSize: 10.5,
                              fontFamily: 'JetBrains Mono',
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                        if (showHint)
                          AnimatedOpacity(
                            opacity: 0.8,
                            duration: const Duration(milliseconds: 180),
                            child: Text(
                              'Pinch · Swipe · Drag',
                              style: TextStyle(color: RacingTheme.textMuted, fontSize: 10),
                            ),
                          ),
                      ],
                    ),
                  ),

                // Interactive viewport scrubber strip across full session timeline
                if (isZoomed)
                  _ViewportScrubber(
                    minFraction: ((_minX - widget.originalMinX) / _fullSpan).clamp(0.0, 1.0),
                    maxFraction: ((_maxX - widget.originalMinX) / _fullSpan).clamp(0.0, 1.0),
                    accentColor: accent,
                    onScrubFraction: _scrubOverviewFraction,
                  )
                else
                  Divider(height: 1, thickness: 1, color: RacingTheme.border.withValues(alpha: 0.45)),

                // Interactive chart canvas
                Expanded(
                  child: ClipRect(
                    child: MouseRegion(
                      cursor: isZoomed ? SystemMouseCursors.grab : SystemMouseCursors.precise,
                      onEnter: (_) => setState(() => _isHovering = true),
                      onExit: (_) => setState(() => _isHovering = false),
                      child: GestureDetector(
                        behavior: HitTestBehavior.translucent,
                        onDoubleTap: _toggleDetailOrFull,
                        child: Listener(
                          behavior: HitTestBehavior.opaque,
                          onPointerSignal: _handlePointerSignal,
                          onPointerPanZoomStart: _handlePanZoomStart,
                          onPointerPanZoomUpdate: _handlePanZoomUpdate,
                          onPointerMove: _handlePointerMove,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(6, 10, 14, 8),
                            child: widget.builder(context, _minX, _maxX),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ViewportScrubber extends StatelessWidget {
  final double minFraction;
  final double maxFraction;
  final Color accentColor;
  final ValueChanged<double> onScrubFraction;

  const _ViewportScrubber({
    required this.minFraction,
    required this.maxFraction,
    required this.accentColor,
    required this.onScrubFraction,
  });

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth.clamp(1.0, double.infinity);
        final thumbW = ((maxFraction - minFraction) * w).clamp(18.0, w);
        final thumbLeft = (minFraction * w).clamp(0.0, (w - thumbW).clamp(0.0, w));

        return MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragDown: (d) => onScrubFraction(d.localPosition.dx / w),
            onHorizontalDragUpdate: (d) => onScrubFraction(d.localPosition.dx / w),
            child: Container(
              height: 6,
              color: RacingTheme.border.withValues(alpha: 0.3),
              child: Stack(
                children: [
                  Positioned(
                    left: thumbLeft,
                    top: 1,
                    bottom: 1,
                    width: thumbW,
                    child: Container(
                      decoration: BoxDecoration(
                        color: accentColor.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(3),
                        boxShadow: [
                          BoxShadow(color: accentColor.withValues(alpha: 0.35), blurRadius: 4),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _HeaderIconButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  const _HeaderIconButton({
    required this.icon,
    required this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(5),
        child: Container(
          width: 22,
          height: 22,
          decoration: BoxDecoration(
            color: RacingTheme.elevatedPanel,
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: RacingTheme.border),
          ),
          child: Icon(
            icon,
            size: 13,
            color: enabled ? RacingTheme.textPrimary : RacingTheme.textMuted.withValues(alpha: 0.35),
          ),
        ),
      ),
    );
  }
}
