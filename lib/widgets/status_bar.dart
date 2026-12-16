import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/serial_service.dart';
import '../state/daq_provider.dart';
import '../theme/racing_theme.dart';

class StatusBar extends StatefulWidget {
  const StatusBar({super.key});

  @override
  State<StatusBar> createState() => _StatusBarState();
}

class _StatusBarState extends State<StatusBar> {
  String _memoryUsage = '0 MB';

  @override
  void initState() {
    super.initState();
    _updateStats();
  }

  void _updateStats() async {
    while (mounted) {
      final bytes = ProcessInfo.currentRss;
      if (mounted) {
        setState(() {
          _memoryUsage = '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
        });
      }
      await Future.delayed(const Duration(seconds: 2));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, ({String themeName, String filename, int samples, double rate, List<String> ports, String? selectedPort})>(
      selector: (_, p) => (
        themeName: p.currentTheme.name,
        filename: p.loadedFileName,
        samples: p.sampleCount,
        rate: p.sampleRate,
        ports: p.availablePorts,
        selectedPort: p.selectedPort,
      ),
      builder: (context, s, _) {
        final bool isConnected = SerialService().isConnected;
        final String statusText = isConnected ? 'Serial: Connected' : 'Serial: Disconnected';
        final Color statusColor = isConnected ? RacingTheme.success : RacingTheme.textMuted;

        return Container(
          height: 26,
          width: double.infinity,
          decoration: BoxDecoration(
            color: RacingTheme.panel,
            border: Border(top: BorderSide(color: RacingTheme.border, width: 1)),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Row(
                children: [
                  Container(width: 7, height: 7, decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle)),
                  const SizedBox(width: 7),
                  Text(statusText, style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 11)),
                  const SizedBox(width: 14),
                  if (s.ports.isNotEmpty)
                    SizedBox(
                      width: 96,
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: s.selectedPort,
                          dropdownColor: RacingTheme.panel,
                          hint: Text('COM', style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11)),
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(fontSize: 11),
                          items: s.ports.map((p) => DropdownMenuItem(value: p, child: Text(p, overflow: TextOverflow.ellipsis))).toList(),
                          onChanged: (val) => Provider.of<DaqProvider>(context, listen: false).setSelectedPort(val),
                        ),
                      ),
                    ),
                ],
              ),
              const Spacer(),
              Text(
                s.samples > 0
                    ? 'Session: ${s.filename} (${s.samples} pts @ ${s.rate.toStringAsFixed(0)} Hz)'
                    : 'No session loaded',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 11, color: RacingTheme.primaryAccent),
              ),
              const Spacer(),
              Text(
                'Theme: ${s.themeName}  •  RAM: $_memoryUsage',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(fontSize: 11, color: RacingTheme.textMuted),
              ),
            ],
          ),
        );
      },
    );
  }
}
