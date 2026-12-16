import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';

class BottomReplayBar extends StatefulWidget {
  const BottomReplayBar({super.key});

  @override
  State<BottomReplayBar> createState() => _BottomReplayBarState();
}

class _BottomReplayBarState extends State<BottomReplayBar> {
  final TextEditingController _jumpTimeController = TextEditingController();

  String _formatTime(int ms) {
    final double sec = ms / 1000.0;
    return '${sec.toStringAsFixed(2)}s';
  }

  @override
  void dispose() {
    _jumpTimeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Selector<DaqProvider, ({String themeId, bool hasData, bool isPlaying, int currentMs, int totalMs, double speed})>(
        selector: (_, p) => (
          themeId: p.selectedThemeId,
          hasData: p.loadedLogData.isNotEmpty,
          isPlaying: p.isPlaying,
          currentMs: p.currentTimestampMs,
          totalMs: p.totalDurationMs,
          speed: p.playbackSpeed,
        ),
        builder: (context, s, _) {
          final provider = Provider.of<DaqProvider>(context, listen: false);
          final double maxMs = s.totalMs > 0 ? s.totalMs.toDouble() : 1.0;
          final double currentMs = s.currentMs.toDouble().clamp(0.0, maxMs);

          return Container(
            height: 62,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: RacingTheme.panel,
              border: Border(top: BorderSide(color: RacingTheme.border, width: 1)),
            ),
            child: Row(
              children: [
                Row(
                  children: [
                    _buildIconButton(
                      icon: Icons.fast_rewind_rounded,
                      tooltip: '-5s',
                      onPressed: s.hasData ? () => provider.seekTo(s.currentMs - 5000) : null,
                    ),
                    const SizedBox(width: 6),
                    _buildIconButton(
                      icon: s.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      tooltip: s.isPlaying ? 'Pause' : 'Play',
                      isPrimary: s.hasData,
                      onPressed: s.hasData ? provider.togglePlayback : null,
                    ),
                    const SizedBox(width: 6),
                    _buildIconButton(
                      icon: Icons.stop_rounded,
                      tooltip: 'Stop',
                      onPressed: s.hasData ? provider.stopPlayback : null,
                    ),
                    const SizedBox(width: 6),
                    _buildIconButton(
                      icon: Icons.fast_forward_rounded,
                      tooltip: '+5s',
                      onPressed: s.hasData ? () => provider.seekTo(s.currentMs + 5000) : null,
                    ),
                  ],
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      SizedBox(
                        height: 22,
                        child: SliderTheme(
                          data: SliderThemeData(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                            overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                            activeTrackColor: RacingTheme.primaryAccent,
                            inactiveTrackColor: RacingTheme.border,
                            thumbColor: RacingTheme.primaryAccent,
                            overlayColor: RacingTheme.primaryAccent.withValues(alpha: 0.2),
                          ),
                          child: Slider(
                            value: currentMs,
                            min: 0,
                            max: maxMs,
                            onChanged: (s.hasData && s.totalMs > 0)
                                ? (val) => provider.seekTo(val.round())
                                : null,
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              _formatTime(s.currentMs),
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: 11,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                            ),
                            Text(
                              _formatTime(s.totalMs),
                              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                    fontFamily: 'JetBrains Mono',
                                    fontSize: 11,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 20),
                Row(
                  children: [
                    Container(
                      height: 32,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      decoration: BoxDecoration(
                        color: RacingTheme.background,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: RacingTheme.border),
                      ),
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<double>(
                          value: s.speed,
                          dropdownColor: RacingTheme.panel,
                          style: Theme.of(context).textTheme.bodySmall,
                          items: const [
                            DropdownMenuItem(value: 0.25, child: Text('0.25x')),
                            DropdownMenuItem(value: 0.5, child: Text('0.5x')),
                            DropdownMenuItem(value: 1.0, child: Text('1.0x')),
                            DropdownMenuItem(value: 2.0, child: Text('2.0x')),
                            DropdownMenuItem(value: 5.0, child: Text('5.0x')),
                          ],
                          onChanged: s.hasData
                              ? (val) {
                                  if (val != null) provider.setPlaybackSpeed(val);
                                }
                              : null,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 72,
                      height: 32,
                      child: TextField(
                        controller: _jumpTimeController,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(color: RacingTheme.textPrimary),
                        decoration: InputDecoration(
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                          hintText: 'Time(s)',
                          hintStyle: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 11),
                          filled: true,
                          fillColor: RacingTheme.background,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide(color: RacingTheme.border),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(6),
                            borderSide: BorderSide(color: RacingTheme.border),
                          ),
                        ),
                        enabled: s.hasData,
                        onSubmitted: (val) {
                          if (s.hasData) {
                            final sec = double.tryParse(val);
                            if (sec != null) provider.seekTo((sec * 1000).round());
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 6),
                    ElevatedButton(
                      onPressed: s.hasData
                          ? () {
                              final sec = double.tryParse(_jumpTimeController.text);
                              if (sec != null) provider.seekTo((sec * 1000).round());
                            }
                          : null,
                      style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(0, 32),
                      ),
                      child: const Text('GO'),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildIconButton({
    required IconData icon,
    required String tooltip,
    VoidCallback? onPressed,
    bool isPrimary = false,
  }) {
    return Tooltip(
      message: tooltip,
      child: Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: isPrimary ? RacingTheme.primaryAccent.withValues(alpha: 0.16) : RacingTheme.background,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: isPrimary ? RacingTheme.primaryAccent : RacingTheme.border),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onPressed,
            hoverColor: RacingTheme.primaryAccent.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
            child: Icon(
              icon,
              size: 19,
              color: onPressed == null
                  ? RacingTheme.textMuted.withValues(alpha: 0.4)
                  : (isPrimary ? RacingTheme.primaryAccent : RacingTheme.textPrimary),
            ),
          ),
        ),
      ),
    );
  }
}
