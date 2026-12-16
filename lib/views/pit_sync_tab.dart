import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/pit_sync_models.dart';
import '../state/daq_provider.dart';
import '../state/pit_sync_provider.dart';
import '../theme/racing_theme.dart';
import 'pit_sync_session_view.dart';

class PitSyncTab extends StatefulWidget {
  final bool isMobile;
  const PitSyncTab({super.key, this.isMobile = false});

  @override
  State<PitSyncTab> createState() => _PitSyncTabState();
}

class _PitSyncTabState extends State<PitSyncTab> {
  void _openDebugSheet(BuildContext context, PitSyncProvider provider) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: RacingTheme.panel,
      shape: RoundedRectangleBorder(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
        side: BorderSide(color: RacingTheme.border),
      ),
      builder: (_) => ChangeNotifierProvider.value(
        value: provider,
        child: Consumer<PitSyncProvider>(
          builder: (ctx, p, _) {
            final logs = p.debugLogs.reversed.toList();
            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.65,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.terminal, color: RacingTheme.primaryAccent, size: 18),
                        const SizedBox(width: 8),
                        Text(
                          'PIT SYNC HTTP DEBUG LOG (${logs.length})',
                          style: TextStyle(color: RacingTheme.textPrimary, fontWeight: FontWeight.bold),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: logs.isEmpty
                              ? null
                              : () {
                                  Clipboard.setData(ClipboardData(
                                    text: logs.map((e) => e.formatLine()).join('\n'),
                                  ));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Copied debug log to clipboard')),
                                  );
                                },
                          icon: const Icon(Icons.copy, size: 16),
                          label: const Text('COPY'),
                        ),
                        TextButton.icon(
                          onPressed: logs.isEmpty ? null : p.clearDebugLogs,
                          icon: const Icon(Icons.delete_outline, size: 16),
                          label: const Text('CLEAR'),
                        ),
                      ],
                    ),
                    const Divider(),
                    Expanded(
                      child: logs.isEmpty
                          ? Center(
                              child: Text('No HTTP events recorded yet.', style: TextStyle(color: RacingTheme.textMuted)),
                            )
                          : ListView.builder(
                              itemCount: logs.length,
                              itemBuilder: (_, idx) {
                                final entry = logs[idx];
                                return Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 4),
                                  child: SelectableText(
                                    entry.formatLine(),
                                    style: TextStyle(
                                      fontFamily: 'JetBrains Mono',
                                      fontSize: 11,
                                      color: entry.isError ? RacingTheme.danger : RacingTheme.textSecondary,
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Selector<DaqProvider, String>(
      selector: (_, p) => p.selectedThemeId,
      builder: (context, _, _) {
        return Consumer<PitSyncProvider>(
          builder: (context, provider, _) {
            final bottomPad = widget.isMobile ? 24.0 : 20.0;
            return ListView(
              padding: EdgeInsets.fromLTRB(18, 18, 18, bottomPad),
              children: [
                _buildConnectionCard(context, provider),
                if (provider.errorMessage != null) ...[
                  const SizedBox(height: 14),
                  _buildErrorBanner(provider),
                ],
                if (provider.transferProgress != null) ...[
                  const SizedBox(height: 14),
                  _buildTransferProgressCard(provider),
                ],
                const SizedBox(height: 18),
                _buildRemoteFilesCard(context, provider),
                const SizedBox(height: 18),
                _buildLocalSessionsCard(context, provider),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildConnectionCard(BuildContext context, PitSyncProvider provider) {
    Color badgeColor;
    String badgeText;
    switch (provider.connectionState) {
      case PitSyncConnectionState.connected:
        badgeColor = RacingTheme.success;
        badgeText = provider.isSyncing ? 'SYNCING' : 'CONNECTED';
        break;
      case PitSyncConnectionState.connecting:
        badgeColor = RacingTheme.warning;
        badgeText = 'CONNECTING';
        break;
      case PitSyncConnectionState.error:
        badgeColor = RacingTheme.danger;
        badgeText = 'UNREACHABLE';
        break;
      case PitSyncConnectionState.disconnected:
        badgeColor = RacingTheme.textMuted;
        badgeText = 'DISCONNECTED';
        break;
    }

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: RacingTheme.cardDecoration(
        radius: 12,
        highlight: provider.connectionState == PitSyncConnectionState.connected,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.wifi_tethering, color: RacingTheme.primaryAccent, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'PIT SYNC • ARION_DAQ',
                      style: TextStyle(color: RacingTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    Text(
                      provider.platform.isAndroid
                          ? 'Joins SSID ARION_DAQ and binds app traffic to 192.168.4.1'
                          : 'Join ARION_DAQ Wi-Fi (pass: arion390), then connect to 192.168.4.1',
                      style: TextStyle(color: RacingTheme.textMuted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.15),
                  border: Border.all(color: badgeColor),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(width: 8, height: 8, decoration: BoxDecoration(color: badgeColor, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Text(badgeText, style: TextStyle(color: badgeColor, fontSize: 11, fontWeight: FontWeight.bold)),
                  ],
                ),
              ),
            ],
          ),
          if (provider.statusMessage != null) ...[
            const SizedBox(height: 10),
            Text(provider.statusMessage!, style: TextStyle(color: RacingTheme.textSecondary, fontSize: 12)),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              ElevatedButton.icon(
                onPressed: (provider.connectionState == PitSyncConnectionState.connecting || provider.isFetchingList || provider.isSyncing)
                    ? null
                    : provider.connectAndFetchFiles,
                icon: const Icon(Icons.wifi_find, size: 16),
                label: Text(provider.connectionState == PitSyncConnectionState.connected ? 'RECONNECT' : 'CONNECT'),
              ),
              if (provider.connectionState == PitSyncConnectionState.connected)
                OutlinedButton.icon(
                  onPressed: (provider.isFetchingList || provider.isSyncing) ? null : provider.refreshFileList,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('REFRESH LIST'),
                ),
              if (provider.connectionState != PitSyncConnectionState.disconnected)
                OutlinedButton.icon(
                  onPressed: provider.disconnect,
                  icon: const Icon(Icons.link_off, size: 16),
                  label: const Text('DISCONNECT'),
                ),
              OutlinedButton.icon(
                onPressed: () => _openDebugSheet(context, provider),
                icon: const Icon(Icons.bug_report_outlined, size: 16),
                label: Text('DEBUG LOG (${provider.debugLogs.length})'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(PitSyncProvider provider) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: RacingTheme.danger.withValues(alpha: 0.12),
        border: Border.all(color: RacingTheme.danger),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(Icons.error_outline, color: RacingTheme.danger, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              provider.errorMessage!,
              style: TextStyle(color: RacingTheme.textPrimary, fontSize: 13),
            ),
          ),
          const SizedBox(width: 12),
          ElevatedButton.icon(
            onPressed: provider.isSyncing || provider.isFetchingList ? null : provider.retryLastAction,
            style: ElevatedButton.styleFrom(backgroundColor: RacingTheme.danger, foregroundColor: Colors.white),
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('RETRY'),
          ),
        ],
      ),
    );
  }

  Widget _buildTransferProgressCard(PitSyncProvider provider) {
    final p = provider.transferProgress!;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: RacingTheme.cardDecoration(radius: 12, highlight: true),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${p.isResuming ? 'Resuming' : 'Downloading'} ${p.currentFileName} (Attempt ${p.attempt}/${p.maxAttempts})',
                  style: TextStyle(color: RacingTheme.primaryAccent, fontWeight: FontWeight.bold, fontSize: 14),
                ),
              ),
              TextButton.icon(
                onPressed: provider.cancelSync,
                icon: Icon(Icons.cancel_outlined, color: RacingTheme.danger, size: 18),
                label: Text('CANCEL', style: TextStyle(color: RacingTheme.danger, fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: p.fileFraction,
            minHeight: 8,
            backgroundColor: RacingTheme.background,
            color: RacingTheme.primaryAccent,
          ),
          const SizedBox(height: 6),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${_formatBytes(p.fileBytesReceived)} / ${_formatBytes(p.fileTotalBytes)} (${(p.fileFraction * 100).toStringAsFixed(1)}%)',
                style: TextStyle(color: RacingTheme.textPrimary, fontSize: 12, fontFamily: 'JetBrains Mono'),
              ),
              Text(
                '${p.speedKbPerSec.toStringAsFixed(1)} KB/s • ETA ${_formatDuration(p.fileEta)}',
                style: TextStyle(color: RacingTheme.textSecondary, fontSize: 12, fontFamily: 'JetBrains Mono'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            'Overall: ${p.completedFiles}/${p.totalFiles} file(s) • ${_formatBytes(p.overallBytesReceived)} / ${_formatBytes(p.overallTotalBytes)} • Total ETA ${_formatDuration(p.overallEta)}',
            style: TextStyle(color: RacingTheme.textMuted, fontSize: 11, fontFamily: 'JetBrains Mono'),
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: p.overallFraction,
            minHeight: 5,
            backgroundColor: RacingTheme.background,
            color: RacingTheme.success,
          ),
        ],
      ),
    );
  }

  Widget _buildRemoteFilesCard(BuildContext context, PitSyncProvider provider) {
    final groups = provider.sessionGroups;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: RacingTheme.cardDecoration(radius: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Text(
                'CAR SD CARD FILES (${provider.remoteFiles.length})',
                style: TextStyle(color: RacingTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 14),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (provider.remoteFiles.isNotEmpty) ...[
                    OutlinedButton(
                      onPressed: provider.isSyncing ? null : provider.selectNewFilesOnly,
                      child: const Text('SELECT NEW'),
                    ),
                    ElevatedButton.icon(
                      onPressed: (provider.isSyncing || provider.selectedFileNames.isEmpty)
                          ? null
                          : provider.downloadSelected,
                      icon: const Icon(Icons.download, size: 16),
                      label: Text('DOWNLOAD SELECTED (${provider.selectedFileNames.length})'),
                    ),
                    ElevatedButton.icon(
                      onPressed: (provider.isSyncing || provider.newFileCount == 0)
                          ? null
                          : provider.syncNew,
                      style: ElevatedButton.styleFrom(backgroundColor: RacingTheme.success, foregroundColor: Colors.black),
                      icon: const Icon(Icons.sync, size: 16),
                      label: Text('SYNC NEW (${provider.newFileCount} • ${_formatBytes(provider.newBytesCount)})'),
                    ),
                  ],
                ],
              ),
            ],
          ),
          const Divider(height: 20),
          if (provider.isFetchingList)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (groups.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Center(
                child: Text(
                  provider.connectionState == PitSyncConnectionState.connected
                      ? 'No files on car SD card.'
                      : 'Connect to the car display to list available race logs.',
                  style: TextStyle(color: RacingTheme.textMuted),
                ),
              ),
            )
          else
            ...groups.map((group) => _buildSessionGroupTile(provider, group)),
        ],
      ),
    );
  }

  Widget _buildSessionGroupTile(PitSyncProvider provider, PitSyncSessionGroup group) {
    final files = group.allFiles;
    final allChecked = files.isNotEmpty && files.every((f) => provider.selectedFileNames.contains(f.name));
    final allDownloaded = files.isNotEmpty && files.every((f) => provider.downloadedMatches.containsKey(f.name));

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: RacingTheme.background,
        border: Border.all(color: RacingTheme.border),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        children: [
          ListTile(
            dense: true,
            leading: Checkbox(
              value: allChecked,
              activeColor: RacingTheme.primaryAccent,
              onChanged: provider.isSyncing ? null : (v) => provider.toggleSessionSelection(group, v ?? false),
            ),
            title: Row(
              children: [
                Text(
                  group.isSession ? 'Session ${group.groupId}' : group.groupId,
                  style: TextStyle(color: RacingTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 14),
                ),
                const SizedBox(width: 10),
                _statusBadge(
                  allDownloaded ? 'ALREADY DOWNLOADED' : 'NEW DATA',
                  allDownloaded ? RacingTheme.success : RacingTheme.primaryAccent,
                ),
              ],
            ),
            subtitle: Text(
              '${files.length} file(s) • ${_formatBytes(group.totalBytes)}',
              style: TextStyle(color: RacingTheme.textMuted, fontSize: 12),
            ),
          ),
          const Divider(height: 1),
          ...files.map((f) {
            final isDownloaded = provider.downloadedMatches.containsKey(f.name);
            final partial = provider.partialSizes[f.name];
            final checked = provider.selectedFileNames.contains(f.name);
            String typeLabel = 'FILE';
            if (f.isSessionDataFile) typeLabel = '50 Hz Data';
            if (f.isSessionEventsFile) typeLabel = 'Events / Laps';
            if (f.name.toUpperCase() == 'TRACKS.CSV') typeLabel = 'Track Gates';
            if (f.name.toUpperCase() == 'CONFIG.TXT') typeLabel = 'Logger Config';

            return ListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 24, right: 16),
              leading: Checkbox(
                value: checked,
                activeColor: RacingTheme.primaryAccent,
                onChanged: provider.isSyncing ? null : (v) => provider.toggleFileSelection(f.name, v ?? false),
              ),
              title: Text(
                f.name,
                style: TextStyle(color: RacingTheme.textPrimary, fontFamily: 'JetBrains Mono', fontSize: 13),
              ),
              subtitle: Text(
                [
                  typeLabel,
                  _formatBytes(f.size),
                  if (partial != null) 'Partial ${_formatBytes(partial)} (resumable)',
                ].join(' • '),
                style: TextStyle(color: partial != null ? RacingTheme.warning : RacingTheme.textMuted, fontSize: 11),
              ),
              trailing: _statusBadge(
                isDownloaded ? 'DOWNLOADED' : (partial != null ? 'PARTIAL' : 'NEW'),
                isDownloaded ? RacingTheme.success : (partial != null ? RacingTheme.warning : RacingTheme.primaryAccent),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildLocalSessionsCard(BuildContext context, PitSyncProvider provider) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: RacingTheme.cardDecoration(radius: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.folder_special_outlined, color: RacingTheme.primaryAccent, size: 20),
              const SizedBox(width: 8),
              Text(
                'SAVED SESSIONS (${provider.localSessions.length})',
                style: TextStyle(color: RacingTheme.textPrimary, fontWeight: FontWeight.bold, fontSize: 14),
              ),
            ],
          ),
          const Divider(height: 20),
          if (provider.localSessions.isEmpty && provider.otherLocalFiles.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text('No synced sessions saved locally yet.', style: TextStyle(color: RacingTheme.textMuted)),
              ),
            )
          else ...[
            ...provider.localSessions.map((bundle) {
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: RacingTheme.background,
                  border: Border.all(color: RacingTheme.border),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: ListTile(
                  title: Text(
                    '${bundle.sessionId} • ${bundle.carDate}',
                    style: TextStyle(color: RacingTheme.textPrimary, fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    [
                      if (bundle.dataEntry != null) '${bundle.dataEntry!.name} (${_formatBytes(bundle.dataEntry!.size)})',
                      if (bundle.eventsEntry != null) '${bundle.eventsEntry!.name} (${_formatBytes(bundle.eventsEntry!.size)})',
                    ].join(' • '),
                    style: TextStyle(color: RacingTheme.textMuted, fontSize: 12),
                  ),
                  trailing: Wrap(
                    spacing: 8,
                    children: [
                      IconButton(
                        tooltip: 'Export / Share Raw CSV',
                        icon: Icon(Icons.ios_share, color: RacingTheme.textSecondary, size: 20),
                        onPressed: () async {
                          final paths = <String>[
                            if (bundle.dataPath != null) bundle.dataPath!,
                            if (bundle.eventsPath != null) bundle.eventsPath!,
                          ];
                          try {
                            final msg = await provider.platform.exportOrShareRawFiles(
                              filePaths: paths,
                              subject: 'ARION DAQ ${bundle.sessionId}',
                            );
                            if (msg != null && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(msg), backgroundColor: RacingTheme.success),
                              );
                            }
                          } catch (e) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Export failed: $e'), backgroundColor: RacingTheme.danger),
                              );
                            }
                          }
                        },
                      ),
                      ElevatedButton(
                        onPressed: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => PitSyncSessionView(
                                session: bundle,
                                platform: provider.platform,
                              ),
                            ),
                          );
                        },
                        child: const Text('VIEW'),
                      ),
                    ],
                  ),
                ),
              );
            }),
            if (provider.otherLocalFiles.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('CAR CONFIG & TRACK FILES', style: TextStyle(color: RacingTheme.textMuted, fontSize: 11, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              ...provider.otherLocalFiles.map((entry) => ListTile(
                    dense: true,
                    title: Text('${entry.name} (${entry.carDate})', style: TextStyle(color: RacingTheme.textPrimary, fontFamily: 'JetBrains Mono', fontSize: 12)),
                    subtitle: Text('${_formatBytes(entry.size)} • sha256 ${entry.sha256.substring(0, 10)}...', style: TextStyle(color: RacingTheme.textMuted, fontSize: 11)),
                    trailing: IconButton(
                      tooltip: 'Export / Share',
                      icon: Icon(Icons.ios_share, color: RacingTheme.textSecondary, size: 18),
                      onPressed: () async {
                        final abs = await provider.storage.resolveAbsolutePath(entry);
                        final msg = await provider.platform.exportOrShareRawFiles(filePaths: [abs], subject: entry.name);
                        if (msg != null && context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(msg), backgroundColor: RacingTheme.success),
                          );
                        }
                      },
                    ),
                  )),
            ],
          ],
        ],
      ),
    );
  }

  Widget _statusBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        border: Border.all(color: color.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold),
      ),
    );
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  static String _formatDuration(Duration? d) {
    if (d == null) return '--:--';
    final total = d.inSeconds;
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m ${s}s';
    return '${s}s';
  }
}
