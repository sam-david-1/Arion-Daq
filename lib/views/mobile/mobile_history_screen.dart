import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../services/file_service.dart';
import '../../services/parameter_registry.dart';
import '../../services/settings_service.dart';
import '../../state/daq_provider.dart';
import '../../theme/mobile_theme.dart';
import '../../widgets/smart_detection_dialog.dart';

class MobileHistoryScreen extends StatefulWidget {
  const MobileHistoryScreen({super.key});

  @override
  State<MobileHistoryScreen> createState() => _MobileHistoryScreenState();
}

class _MobileHistoryScreenState extends State<MobileHistoryScreen> {
  List<Map<String, dynamic>> _history = [];

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    setState(() {
      _history = SettingsService().getSessionHistory();
    });
  }

  Future<void> _loadSession(String filepath, String filename) async {
    try {
      final fileService = FileService();
      final data = await fileService.parseCsvLog(filepath);
      if (data.isNotEmpty && mounted) {
        final int duration = data.last['Time_ms']?.toInt() ?? 0;
        final provider = Provider.of<DaqProvider>(context, listen: false);
        provider.loadLogData(data, duration, filename: filename, filepath: filepath);

        final unknown = ParameterRegistry().unknownRawNames;
        if (unknown.isNotEmpty && mounted && !provider.hasShownSmartDetection) {
          provider.markSmartDetectionShown();
          showDialog(
            context: context,
            barrierDismissible: false,
            builder: (context) => SmartDetectionDialog(unknownChannels: unknown),
          );
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Loaded $filename'), backgroundColor: MobileTheme.successGlow),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Error loading $filename: $e'), backgroundColor: MobileTheme.dangerGlow),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, ({String themeId, String loadedFile})>(
      selector: (_, p) => (themeId: p.selectedThemeId, loadedFile: p.loadedFileName),
      builder: (context, _, _) {
        final latest = SettingsService().getSessionHistory();
        if (latest.length != _history.length) {
          _history = latest;
        }

        if (_history.isEmpty) {
          return Center(
            child: Text('No saved sessions yet.', style: TextStyle(color: MobileTheme.textMuted, fontSize: 15)),
          );
        }

        return RefreshIndicator(
          onRefresh: _loadHistory,
          child: ListView.builder(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
            physics: const AlwaysScrollableScrollPhysics(parent: BouncingScrollPhysics()),
            itemCount: _history.length,
            itemBuilder: (context, index) {
              final session = _history[index];
              final filename = session['filename']?.toString() ?? 'Unknown';
              final date = DateTime.tryParse(session['date']?.toString() ?? '') ?? DateTime.now();
              final formattedDate = DateFormat('MMM d, yyyy • h:mm a').format(date);
              final duration = ((session['duration'] as num?) ?? 0) / 1000.0;

              return GestureDetector(
                onTap: () => _loadSession(session['filepath']?.toString() ?? filename, filename),
                child: Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(16),
                  decoration: MobileTheme.glassDecoration(radius: 18),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: MobileTheme.primaryNeon.withValues(alpha: 0.14),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.history_rounded, color: MobileTheme.primaryNeon, size: 22),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              filename,
                              style: TextStyle(color: MobileTheme.textBright, fontSize: 15, fontWeight: FontWeight.bold),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Text(formattedDate, style: TextStyle(color: MobileTheme.textMuted, fontSize: 12)),
                          ],
                        ),
                      ),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${duration.toStringAsFixed(1)}s',
                            style: TextStyle(
                              color: MobileTheme.primaryNeon,
                              fontSize: 14,
                              fontFamily: 'JetBrains Mono',
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text('${session['samples']} pts', style: TextStyle(color: MobileTheme.textMuted, fontSize: 11)),
                        ],
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        icon: Icon(Icons.delete_outline, color: MobileTheme.textMuted, size: 19),
                        onPressed: () async {
                          await SettingsService().deleteSessionHistory(filename);
                          _loadHistory();
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        );
      },
    );
  }
}
