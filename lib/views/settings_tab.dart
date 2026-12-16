import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/ai_service.dart';
import '../services/settings_service.dart';
import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';
import '../widgets/channel_configuration_dialog.dart';
import '../widgets/custom_channel_editor.dart';
import '../widgets/theme_picker_sheet.dart';

class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key});

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  bool _obscureApiKey = true;
  bool _isTestingAi = false;
  String _aiTestResult = '';

  late final TextEditingController _driverNameCtrl;
  late final TextEditingController _driverNumberCtrl;
  late final TextEditingController _geminiKeyCtrl;
  late final TextEditingController _groqKeyCtrl;
  late final TextEditingController _brakeWarnCtrl;
  late final TextEditingController _brakeDangerCtrl;
  late final TextEditingController _tpsWotCtrl;
  late final TextEditingController _steerExtremeCtrl;
  late final TextEditingController _renameCtrl;

  @override
  void initState() {
    super.initState();
    final s = SettingsService();
    _driverNameCtrl = TextEditingController(text: s.driverName);
    _driverNumberCtrl = TextEditingController(text: s.driverNumber);
    _geminiKeyCtrl = TextEditingController(text: s.geminiApiKey);
    _groqKeyCtrl = TextEditingController(text: s.groqApiKey);
    _brakeWarnCtrl = TextEditingController(text: s.brakeWarningThreshold.toString());
    _brakeDangerCtrl = TextEditingController(text: s.brakeDangerThreshold.toString());
    _tpsWotCtrl = TextEditingController(text: s.tpsWotThreshold.toString());
    _steerExtremeCtrl = TextEditingController(text: s.steeringExtremeThreshold.toString());
    _renameCtrl = TextEditingController();
  }

  @override
  void dispose() {
    _driverNameCtrl.dispose();
    _driverNumberCtrl.dispose();
    _geminiKeyCtrl.dispose();
    _groqKeyCtrl.dispose();
    _brakeWarnCtrl.dispose();
    _brakeDangerCtrl.dispose();
    _tpsWotCtrl.dispose();
    _steerExtremeCtrl.dispose();
    _renameCtrl.dispose();
    super.dispose();
  }

  Future<void> _testAiConnection(String model) async {
    setState(() {
      _isTestingAi = true;
      _aiTestResult = 'Testing $model...';
    });
    final settings = SettingsService();
    String res;
    if (model == 'gemini') {
      res = settings.geminiApiKey.isEmpty
          ? 'Error: Gemini API key is not set.'
          : await AiService.askGemini(settings.geminiApiKey, 'You are a helpful AI.', [], "Say 'hello'.");
    } else {
      res = settings.groqApiKey.isEmpty
          ? 'Error: Groq API key is not set.'
          : await AiService.askGroq(settings.groqApiKey, 'You are a helpful AI.', [], "Say 'hello'.");
    }
    if (!mounted) return;
    setState(() {
      _isTestingAi = false;
      _aiTestResult = !res.startsWith('Error')
          ? 'Connected ✓  (failover is active if both keys are set)'
          : 'Failed: $res';
    });
  }

  Widget _buildSectionTitle(String title) {
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 10),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              fontSize: 12,
              letterSpacing: 1.2,
              color: RacingTheme.primaryAccent,
              fontWeight: FontWeight.bold,
            ),
      ),
    );
  }

  Widget _buildPanel(List<Widget> children, {CrossAxisAlignment align = CrossAxisAlignment.stretch}) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: RacingTheme.cardDecoration(radius: 12),
      child: Column(
        crossAxisAlignment: align,
        children: children,
      ),
    );
  }

  Widget _buildTextInput(
    String label,
    TextEditingController ctrl,
    Function(String) onChanged, {
    bool isNumber = false,
    bool isPassword = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: Theme.of(context).textTheme.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 12),
          Row(
            children: [
              SizedBox(
                width: isNumber ? 76 : 180,
                height: 34,
                child: TextField(
                  controller: ctrl,
                  obscureText: isPassword && _obscureApiKey,
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(fontSize: 13),
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                    filled: true,
                    fillColor: RacingTheme.background,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: RacingTheme.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(color: RacingTheme.border),
                    ),
                  ),
                  onChanged: onChanged,
                ),
              ),
              if (isPassword)
                IconButton(
                  icon: Icon(_obscureApiKey ? Icons.visibility : Icons.visibility_off, size: 16, color: RacingTheme.textMuted),
                  onPressed: () => setState(() => _obscureApiKey = !_obscureApiKey),
                  padding: const EdgeInsets.only(left: 4),
                  constraints: const BoxConstraints(),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildThresholdInput(String label, TextEditingController ctrl, Function(double) onSubmittedValue) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: Theme.of(context).textTheme.bodyMedium)),
          SizedBox(
            width: 84,
            height: 34,
            child: TextField(
              controller: ctrl,
              style: Theme.of(context).textTheme.displaySmall?.copyWith(fontSize: 13),
              decoration: InputDecoration(
                contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                filled: true,
                fillColor: RacingTheme.background,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: RacingTheme.border),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: RacingTheme.border),
                ),
              ),
              onSubmitted: (val) {
                final v = double.tryParse(val);
                if (v != null) onSubmittedValue(v);
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToggle(String label, bool value, Function(bool) onChanged) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: Text(label, style: Theme.of(context).textTheme.bodyMedium)),
          Switch(
            value: value,
            activeThumbColor: RacingTheme.primaryAccent,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _buildSlider(String label, double value, double min, double max, int divisions, Function(double) onChanged) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
          Expanded(
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              divisions: divisions,
              activeColor: RacingTheme.primaryAccent,
              onChanged: onChanged,
            ),
          ),
          SizedBox(
            width: 40,
            child: Text(value.toStringAsFixed(1), textAlign: TextAlign.right, style: Theme.of(context).textTheme.displaySmall?.copyWith(fontSize: 13)),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopLayout(BuildContext context, SettingsService s) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(24, 22, 24, 56),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle('DISPLAY THEME'),
          _buildPanel([
            const ArionThemeSelectorRow(),
          ]),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionTitle('DRIVER PROFILE'),
                    _buildPanel([
                      _buildTextInput('Driver Name', _driverNameCtrl, (v) => s.setDriverName(v)),
                      _buildTextInput('Driver Number', _driverNumberCtrl, (v) => s.setDriverNumber(v), isNumber: true),
                    ]),
                    const SizedBox(height: 16),
                    _buildSectionTitle('AI CONFIGURATION'),
                    _buildPanel([
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('AI Provider', style: Theme.of(context).textTheme.bodyMedium),
                          DropdownButton<String>(
                            value: s.aiProvider,
                            dropdownColor: RacingTheme.panel,
                            style: TextStyle(color: RacingTheme.textPrimary, fontSize: 13),
                            items: const [
                              DropdownMenuItem(value: 'gemini', child: Text('Gemini (Direct)')),
                              DropdownMenuItem(value: 'groq', child: Text('Groq (Llama)')),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                s.setAiProvider(val).then((_) {
                                  if (mounted) setState(() {});
                                });
                              }
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      _buildTextInput('Gemini API Key', _geminiKeyCtrl, (v) => s.setGeminiApiKey(v), isPassword: true),
                      _buildTextInput('Groq API Key', _groqKeyCtrl, (v) => s.setGroqApiKey(v), isPassword: true),
                      Text(
                        'Set both keys for automatic failover. Key type is auto-detected.',
                        style: TextStyle(color: RacingTheme.textMuted, fontSize: 11, fontStyle: FontStyle.italic),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          ElevatedButton(
                            onPressed: _isTestingAi ? null : () => _testAiConnection(s.aiProvider),
                            style: ElevatedButton.styleFrom(minimumSize: const Size(110, 34)),
                            child: _isTestingAi
                                ? SizedBox(width: 14, height: 14, child: CircularProgressIndicator(color: RacingTheme.primaryAccentText, strokeWidth: 2))
                                : const Text('Test Connection'),
                          ),
                        ],
                      ),
                      if (_aiTestResult.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 10.0),
                          child: Text(
                            _aiTestResult,
                            style: TextStyle(
                              color: _aiTestResult.startsWith('Connected') ? RacingTheme.success : RacingTheme.danger,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                    ]),
                    const SizedBox(height: 16),
                    _buildSectionTitle('THRESHOLDS'),
                    _buildPanel([
                      _buildThresholdInput('Brake Pressure Warning (bar)', _brakeWarnCtrl, (v) {
                        s.setBrakeWarningThreshold(v).then((_) {
                          if (!context.mounted) return;
                          setState(() {});
                          Provider.of<DaqProvider>(context, listen: false).reloadSettings();
                        });
                      }),
                      _buildThresholdInput('Brake Pressure Danger (bar)', _brakeDangerCtrl, (v) {
                        s.setBrakeDangerThreshold(v).then((_) {
                          if (!context.mounted) return;
                          setState(() {});
                          Provider.of<DaqProvider>(context, listen: false).reloadSettings();
                        });
                      }),
                      _buildThresholdInput('TPS WOT Threshold (° / %)', _tpsWotCtrl, (v) {
                        s.setTpsWotThreshold(v).then((_) {
                          if (!context.mounted) return;
                          setState(() {});
                          Provider.of<DaqProvider>(context, listen: false).reloadSettings();
                        });
                      }),
                      _buildThresholdInput('Steering Extreme Threshold (°)', _steerExtremeCtrl, (v) {
                        s.setSteeringExtremeThreshold(v).then((_) {
                          if (!context.mounted) return;
                          setState(() {});
                          Provider.of<DaqProvider>(context, listen: false).reloadSettings();
                        });
                      }),
                    ]),
                  ],
                ),
              ),
              const SizedBox(width: 24),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSectionTitle('CHART & DISPLAY'),
                    _buildPanel([
                      _buildSlider('Chart Line Thickness', s.chartLineThickness, 1.0, 3.0, 4, (v) {
                        s.setChartLineThickness(v).then((_) {
                          if (!context.mounted) return;
                          setState(() {});
                          Provider.of<DaqProvider>(context, listen: false).reloadSettings();
                        });
                      }),
                      _buildToggle('Show Data Points on Charts', s.showDataPoints, (v) {
                        s.setShowDataPoints(v).then((_) {
                          if (!context.mounted) return;
                          setState(() {});
                          Provider.of<DaqProvider>(context, listen: false).reloadSettings();
                        });
                      }),
                      _buildToggle('Smoothing Filter (Moving Average)', s.enableTelemetrySmoothing, (v) {
                        s.setEnableTelemetrySmoothing(v).then((_) {
                          if (!context.mounted) return;
                          setState(() {});
                          Provider.of<DaqProvider>(context, listen: false).reloadSettings();
                        });
                      }),
                    ]),
                    const SizedBox(height: 16),
                    _buildSectionTitle('SESSION'),
                    _buildPanel([
                      _buildToggle('Auto-load last session on startup', s.autoLoadLastSession, (v) {
                        s.setAutoLoadLastSession(v).then((_) {
                          if (mounted) setState(() {});
                        });
                      }),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('Max Session History Count', style: Theme.of(context).textTheme.bodyMedium),
                          DropdownButton<int>(
                            value: s.maxSessionHistory,
                            dropdownColor: RacingTheme.panel,
                            style: Theme.of(context).textTheme.bodySmall,
                            items: const [
                              DropdownMenuItem(value: 5, child: Text('5')),
                              DropdownMenuItem(value: 10, child: Text('10')),
                              DropdownMenuItem(value: 20, child: Text('20')),
                            ],
                            onChanged: (val) {
                              if (val != null) {
                                s.setMaxSessionHistory(val).then((_) {
                                  if (mounted) setState(() {});
                                });
                              }
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      ElevatedButton.icon(
                        onPressed: () {
                          s.clearSessionHistory();
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Cache and Session History Cleared')),
                          );
                        },
                        icon: const Icon(Icons.delete_outline, size: 16, color: Colors.white),
                        label: const Text('CLEAR LOCAL CACHE', style: TextStyle(color: Colors.white)),
                        style: ElevatedButton.styleFrom(backgroundColor: RacingTheme.danger),
                      ),
                    ]),
                    const SizedBox(height: 16),
                    _buildSectionTitle('DATA PIPELINE'),
                    _buildPanel([
                      Text('Channel Renames Map (Orig:New)', style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 36,
                        child: TextField(
                          controller: _renameCtrl,
                          style: Theme.of(context).textTheme.bodyMedium,
                          decoration: InputDecoration(
                            hintText: 'e.g. EngineTemp:Water (°C)',
                            hintStyle: TextStyle(color: RacingTheme.textMuted, fontSize: 12),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 10),
                            filled: true,
                            fillColor: RacingTheme.background,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: RacingTheme.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(8),
                              borderSide: BorderSide(color: RacingTheme.border),
                            ),
                          ),
                          onSubmitted: (val) {
                            if (val.contains(':')) {
                              final parts = val.split(':');
                              s.setChannelRename(parts[0].trim(), parts[1].trim());
                              _renameCtrl.clear();
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Saved rename ${parts[0].trim()} → ${parts[1].trim()}')),
                              );
                            }
                          },
                        ),
                      ),
                      const SizedBox(height: 14),
                      OutlinedButton.icon(
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (context) => const ChannelConfigurationDialog(),
                          );
                        },
                        icon: Icon(Icons.settings_input_component, size: 15, color: RacingTheme.primaryAccent),
                        label: Text('Channel Configuration', style: TextStyle(color: RacingTheme.primaryAccent, fontSize: 12)),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: RacingTheme.primaryAccent.withValues(alpha: 0.5)),
                          minimumSize: const Size(0, 38),
                        ),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () {
                          showDialog(
                            context: context,
                            builder: (context) => const CustomChannelEditor(),
                          );
                        },
                        icon: Icon(Icons.calculate, size: 15, color: RacingTheme.primaryAccent),
                        label: Text('Math Channels', style: TextStyle(color: RacingTheme.primaryAccent, fontSize: 12)),
                        style: OutlinedButton.styleFrom(
                          side: BorderSide(color: RacingTheme.primaryAccent.withValues(alpha: 0.5)),
                          minimumSize: const Size(0, 38),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 16),
                    _buildSectionTitle('ABOUT'),
                    _buildPanel([
                      Text('ARION DAQ • AR25 Season 2026', style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      Text('Platforms: Windows x64 + Android (with PIT SYNC Wi-Fi transfer)', style: Theme.of(context).textTheme.bodySmall),
                    ]),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMobileLayout(BuildContext context, SettingsService s) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionTitle('DISPLAY THEME'),
          const ArionThemeSelectorRow(),
          const SizedBox(height: 16),
          _buildSectionTitle('DRIVER PROFILE'),
          _buildPanel([
            _buildTextInput('Driver Name', _driverNameCtrl, (v) => s.setDriverName(v)),
            _buildTextInput('Driver Number', _driverNumberCtrl, (v) => s.setDriverNumber(v), isNumber: true),
          ]),
          const SizedBox(height: 16),
          _buildSectionTitle('THRESHOLDS'),
          _buildPanel([
            _buildThresholdInput('Brake Warning (bar)', _brakeWarnCtrl, (v) {
              s.setBrakeWarningThreshold(v).then((_) {
                if (!context.mounted) return;
                Provider.of<DaqProvider>(context, listen: false).reloadSettings();
              });
            }),
            _buildThresholdInput('Brake Danger (bar)', _brakeDangerCtrl, (v) {
              s.setBrakeDangerThreshold(v).then((_) {
                if (!context.mounted) return;
                Provider.of<DaqProvider>(context, listen: false).reloadSettings();
              });
            }),
            _buildThresholdInput('TPS WOT Threshold (°)', _tpsWotCtrl, (v) {
              s.setTpsWotThreshold(v).then((_) {
                if (!context.mounted) return;
                Provider.of<DaqProvider>(context, listen: false).reloadSettings();
              });
            }),
          ]),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = SettingsService();
    return Selector<DaqProvider, String>(
      selector: (_, p) => p.selectedThemeId,
      builder: (context, _, _) {
        if (!kIsWeb && Platform.isAndroid) {
          return _buildMobileLayout(context, s);
        }
        return _buildDesktopLayout(context, s);
      },
    );
  }
}
