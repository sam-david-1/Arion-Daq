import 'dart:async';
import 'dart:io';

import 'package:csv/csv.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';

import '../services/ai_service.dart';
import '../services/file_service.dart';
import '../services/parameter_registry.dart';
import '../services/pdf_service.dart';
import '../services/serial_service.dart';
import '../services/settings_service.dart';
import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';
import 'smart_detection_dialog.dart';
import 'theme_picker_sheet.dart';

class TopBar extends StatefulWidget {
  final TabController tabController;
  const TopBar({super.key, required this.tabController});

  @override
  State<TopBar> createState() => _TopBarState();
}

class _TopBarState extends State<TopBar> {
  final SerialService _serialService = SerialService();
  final FileService _fileService = FileService();

  StreamSubscription? _telemetrySub;
  StreamSubscription? _rawLogsSub;

  bool _isSearchExpanded = false;
  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  final LayerLink _searchLayerLink = LayerLink();
  OverlayEntry? _searchOverlay;

  @override
  void initState() {
    super.initState();
    _loadPorts();
  }

  @override
  void dispose() {
    _telemetrySub?.cancel();
    _rawLogsSub?.cancel();
    _searchController.dispose();
    _searchOverlay?.remove();
    super.dispose();
  }

  Future<void> _loadPorts() async {
    final ports = await _serialService.getAvailablePorts();
    if (mounted) {
      Provider.of<DaqProvider>(context, listen: false).setAvailablePorts(ports);
    }
  }

  Future<void> _pickAndLoadFile(DaqProvider provider) async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['csv', 'txt'],
    );

    if (result != null && result.files.single.path != null) {
      try {
        final path = result.files.single.path!;
        final filename = result.files.single.name;
        final data = await _fileService.parseCsvLog(path);
        if (data.isNotEmpty) {
          final int duration = data.last['Time_ms']?.toInt() ?? 0;
          provider.loadLogData(data, duration, filename: filename, filepath: path);

          final unknown = ParameterRegistry().unknownRawNames;
          if (unknown.isNotEmpty && mounted && !provider.hasShownSmartDetection) {
            provider.markSmartDetectionShown();
            showDialog(
              context: context,
              barrierDismissible: false,
              builder: (context) => SmartDetectionDialog(unknownChannels: unknown),
            );
          }
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Failed to load log: $e'), backgroundColor: RacingTheme.danger),
          );
        }
      }
    }
  }

  Future<void> _handleExport(String type, DaqProvider provider) async {
    if (provider.loadedLogData.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No data loaded to export.')));
      return;
    }

    final outputDir = await FilePicker.platform.getDirectoryPath();
    if (outputDir == null) return;

    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch.toString();

      if (type == 'CSV') {
        final rows = <List<dynamic>>[
          provider.loadedLogData.first.keys.toList(),
          ...provider.loadedLogData.map((item) => item.values.toList()),
        ];
        final csv = const ListToCsvConverter().convert(rows);
        await File(p.join(outputDir, 'export_$timestamp.csv')).writeAsString(csv);
      } else if (type == 'Excel') {
        final excel = Excel.createExcel();
        final sheet = excel['Sheet1'];
        sheet.appendRow(provider.loadedLogData.first.keys.map((k) => TextCellValue(k)).toList());
        for (final item in provider.loadedLogData) {
          sheet.appendRow(item.values.map((v) {
            if (v is num) return DoubleCellValue(v.toDouble());
            return TextCellValue(v?.toString() ?? '');
          }).toList());
        }
        final bytes = excel.save();
        if (bytes != null) {
          await File(p.join(outputDir, 'export_$timestamp.xlsx')).writeAsBytes(bytes);
        }
      } else if (type == 'PDF') {
        final history = SettingsService().getSessionHistory();
        final filename = history.isNotEmpty ? (history.first['filename']?.toString() ?? 'Log') : provider.loadedFileName;
        await PdfService.exportPdf(provider, p.join(outputDir, 'export_$timestamp.pdf'), filename);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Exported $type to $outputDir'), backgroundColor: RacingTheme.success),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Export failed: $e'), backgroundColor: RacingTheme.danger),
        );
      }
    }
  }

  void _showSearchOverlay(BuildContext context, String result) {
    _searchOverlay?.remove();
    _searchOverlay = OverlayEntry(
      builder: (context) => Positioned(
        width: 320,
        child: CompositedTransformFollower(
          link: _searchLayerLink,
          offset: const Offset(-260, 42),
          showWhenUnlinked: false,
          child: Material(
            elevation: 8,
            color: RacingTheme.panel,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(10),
              side: BorderSide(color: RacingTheme.primaryAccent, width: 1),
            ),
            child: Padding(
              padding: const EdgeInsets.all(14.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('AI Search Result', style: TextStyle(color: RacingTheme.primaryAccent, fontSize: 11, fontWeight: FontWeight.bold)),
                      InkWell(
                        onTap: () {
                          _searchOverlay?.remove();
                          _searchOverlay = null;
                        },
                        child: Icon(Icons.close, size: 14, color: RacingTheme.textMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(result, style: TextStyle(color: RacingTheme.textPrimary, fontSize: 12)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    Overlay.of(context).insert(_searchOverlay!);
  }

  void _handleSearch(String query, DaqProvider provider) async {
    if (query.trim().isEmpty) return;
    setState(() => _isSearching = true);

    final contextStr = provider.buildAiContext();
    final response = await AiService.ask(
      '',
      contextStr,
      [],
      'Answer this query about the telemetry data concisely: $query',
    );

    if (!mounted) return;
    setState(() => _isSearching = false);
    _showSearchOverlay(context, response);
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, ({String themeId, bool hasData, bool isPlaying, String? selectedPort})>(
      selector: (_, p) => (
        themeId: p.selectedThemeId,
        hasData: p.loadedLogData.isNotEmpty,
        isPlaying: p.isPlaying,
        selectedPort: p.selectedPort,
      ),
      builder: (context, state, _) {
        final provider = Provider.of<DaqProvider>(context, listen: false);
        final String statusText = state.hasData ? (state.isPlaying ? 'REPLAY' : 'PAUSED') : 'NO SESSION';
        final Color statusColor = state.hasData ? RacingTheme.success : RacingTheme.textMuted;

        return Container(
          height: 52,
          decoration: BoxDecoration(
            color: RacingTheme.panel,
            border: Border(bottom: BorderSide(color: RacingTheme.border, width: 1)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(
                    'assets/images/team_logo.png',
                    width: 26,
                    height: 26,
                    fit: BoxFit.contain,
                    errorBuilder: (c, e, s) => Icon(Icons.speed, size: 22, color: RacingTheme.primaryAccent),
                  ),
                  const SizedBox(width: 8),
                  Text('ARION ', style: Theme.of(context).textTheme.displaySmall?.copyWith(color: RacingTheme.primaryAccent, fontSize: 15, fontWeight: FontWeight.w800)),
                  Text('DAQ', style: Theme.of(context).textTheme.displaySmall?.copyWith(color: RacingTheme.textPrimary, fontSize: 15)),
                ],
              ),
              const SizedBox(width: 16),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: RacingTheme.background,
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: RacingTheme.border),
                ),
                child: Row(
                  children: [
                    Container(width: 7, height: 7, decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text(statusText, style: Theme.of(context).textTheme.labelSmall?.copyWith(color: RacingTheme.textPrimary, fontSize: 11, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Theme(
                  data: Theme.of(context).copyWith(
                    splashColor: RacingTheme.primaryAccent.withValues(alpha: 0.08),
                    highlightColor: RacingTheme.primaryAccent.withValues(alpha: 0.05),
                    hoverColor: RacingTheme.primaryAccent.withValues(alpha: 0.04),
                  ),
                  child: TabBar(
                    controller: widget.tabController,
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    indicatorColor: RacingTheme.primaryAccent,
                    indicatorWeight: 2.5,
                    indicatorSize: TabBarIndicatorSize.tab,
                    dividerColor: Colors.transparent,
                    labelColor: RacingTheme.primaryAccent,
                    unselectedLabelColor: RacingTheme.textMuted,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 14),
                    labelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.9,
                        ),
                    unselectedLabelStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.5,
                        ),
                    tabs: const [
                      Tab(text: 'ANALYSIS'),
                      Tab(text: 'OVERVIEW'),
                      Tab(text: 'BRAKES'),
                      Tab(text: 'DYNAMICS'),
                      Tab(text: 'CHANNELS'),
                      Tab(text: 'HISTORY'),
                      Tab(text: 'CONVERT'),
                      Tab(text: 'MAP'),
                      Tab(text: 'SERIAL'),
                      Tab(text: 'PIT SYNC'),
                      Tab(text: 'SETTINGS'),
                    ],
                  ),
                ),
              ),
              if (_isSearchExpanded)
                CompositedTransformTarget(
                  link: _searchLayerLink,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    width: 210,
                    height: 34,
                    margin: const EdgeInsets.symmetric(horizontal: 6),
                    child: TextField(
                      controller: _searchController,
                      style: TextStyle(fontSize: 12, color: RacingTheme.textPrimary),
                      decoration: InputDecoration(
                        hintText: 'Ask AI about data...',
                        hintStyle: TextStyle(color: RacingTheme.textMuted, fontSize: 12),
                        filled: true,
                        fillColor: RacingTheme.background,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: RacingTheme.primaryAccent),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: RacingTheme.primaryAccent),
                        ),
                        suffixIcon: _isSearching
                            ? Padding(
                                padding: const EdgeInsets.all(9),
                                child: CircularProgressIndicator(strokeWidth: 2, color: RacingTheme.primaryAccent),
                              )
                            : IconButton(
                                icon: const Icon(Icons.close, size: 16),
                                onPressed: () {
                                  setState(() => _isSearchExpanded = false);
                                  _searchController.clear();
                                  _searchOverlay?.remove();
                                  _searchOverlay = null;
                                },
                              ),
                      ),
                      onSubmitted: (val) => _handleSearch(val, provider),
                    ),
                  ),
                )
              else
                IconButton(
                  icon: Icon(Icons.search, size: 20, color: RacingTheme.primaryAccent),
                  tooltip: 'Search Telemetry (AI)',
                  onPressed: () => setState(() => _isSearchExpanded = true),
                ),
              IconButton(
                icon: Icon(Icons.palette_outlined, size: 20, color: RacingTheme.primaryAccent),
                tooltip: 'Display Themes',
                onPressed: () => showArionThemePicker(context, asSheet: false),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.download, size: 20),
                tooltip: 'Export Data',
                color: RacingTheme.panel,
                onSelected: (val) => _handleExport(val, provider),
                itemBuilder: (context) => const [
                  PopupMenuItem(value: 'CSV', child: Text('Export CSV')),
                  PopupMenuItem(value: 'Excel', child: Text('Export Excel')),
                  PopupMenuItem(value: 'PDF', child: Text('Export PDF')),
                ],
              ),
              const SizedBox(width: 6),
              ElevatedButton.icon(
                icon: const Icon(Icons.folder_open, size: 16),
                label: const Text('LOAD LOG'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: RacingTheme.primaryAccent,
                  foregroundColor: RacingTheme.primaryAccentText,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  minimumSize: const Size(0, 34),
                ),
                onPressed: () => _pickAndLoadFile(provider),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                icon: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _serialService.isConnected ? RacingTheme.success : RacingTheme.danger,
                    shape: BoxShape.circle,
                  ),
                ),
                label: Text(_serialService.isConnected ? 'DISCONNECT' : 'SERIAL'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: RacingTheme.textPrimary,
                  side: BorderSide(color: RacingTheme.border),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 34),
                ),
                onPressed: () async {
                  if (_serialService.isConnected) {
                    _serialService.disconnect();
                    _telemetrySub?.cancel();
                    _rawLogsSub?.cancel();
                    if (mounted) setState(() {});
                    return;
                  }
                  if (state.selectedPort == null) {
                    await _loadPorts();
                    if (!context.mounted) return;
                    if (provider.selectedPort == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('No USB/COM serial device detected.')),
                      );
                      return;
                    }
                  }
                  try {
                    await _serialService.connect(provider.selectedPort!);
                    _telemetrySub = _serialService.telemetryStream.listen(provider.updateLiveSensorValues);
                    _rawLogsSub = _serialService.rawLogsStream.listen((line) {
                      if (!provider.pauseAutoScroll) {
                        provider.addRawSerialLog(line);
                      }
                    });
                    if (mounted) setState(() {});
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('Serial connection failed: $e'), backgroundColor: RacingTheme.danger),
                      );
                    }
                  }
                },
              ),
              const SizedBox(width: 4),
            ],
          ),
        );
      },
    );
  }
}
