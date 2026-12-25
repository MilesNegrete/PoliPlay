import 'eink.dart';

import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, MethodChannel;
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

enum DiagnosticEvent {
  scanCompleted('Scan completed'),
  scanFailed('Scan failed'),
  scanSaveFailed('Scan could not be saved'),
  folderPickerFailed('Folder access failed'),
  music('Music player error'),
  audioCommand('Audio control failed'),
  audiobook('Audiobook playback failed'),
  video('Video playback failed');

  const DiagnosticEvent(this.label);
  final String label;
}

// Only these fields cross the reporting boundary. Never store exception text.
typedef _Entry = ({DiagnosticEvent event, DateTime time, int? milliseconds});
final diagnosticLog = DiagnosticLog(
  () async =>
      File('${(await getApplicationSupportDirectory()).path}/diagnostics.json'),
);

class DiagnosticLog extends ChangeNotifier {
  DiagnosticLog(this.storage);
  final Future<File> Function() storage;
  final _entries = <_Entry>[];
  Future<void>? _loading;
  Future<void> _writes = Future.value();
  bool memoryOnly = false;

  Future<void> load() => _loading ??= _read();
  Future<void> _read() async {
    try {
      final file = await storage();
      if (!await file.exists()) return;
      final data = jsonDecode(await file.readAsString()) as List;
      for (final row in data.take(11)) {
        final event = DiagnosticEvent.values.byName(row['event'] as String);
        _entries.add((
          event: event,
          time: DateTime.parse(row['time'] as String).toUtc(),
          milliseconds: row['ms'] as int?,
        ));
      }
    } catch (_) {
      memoryOnly = true;
    }
  }

  Future<void> record(DiagnosticEvent event, {Duration? duration}) async {
    final time = DateTime.now().toUtc();
    await load();
    if (duration != null) _entries.removeWhere((e) => e.milliseconds != null);
    _entries.insert(0, (
      event: event,
      time: time,
      milliseconds: duration?.inMilliseconds,
    ));
    if (_entries.where((e) => e.milliseconds == null).length > 10) {
      _entries.removeAt(_entries.lastIndexWhere((e) => e.milliseconds == null));
    }
    await _save();
  }

  Future<void> clear() async {
    await load();
    _entries.clear();
    await _save();
  }

  Future<void> _save() {
    notifyListeners();
    return _writes = _writes.then((_) async {
      try {
        final file = await storage();
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(
          jsonEncode([
            for (final e in _entries)
              {
                'event': e.event.name,
                'time': e.time.toIso8601String(),
                'ms': e.milliseconds,
              },
          ]),
          flush: true,
        );
        await tmp.rename(file.path);
        memoryOnly = false;
      } catch (_) {
        memoryOnly = true;
      }
      notifyListeners();
    });
  }

  String get summary {
    final scan = _entries.where((e) => e.milliseconds != null).firstOrNull;
    final issues = _entries.where((e) => e.milliseconds == null);
    String describe(_Entry e) =>
        '${e.time.toIso8601String()}  ${e.event.label}';
    return [
      'Last scan',
      if (scan == null)
        'No scan recorded'
      else
        '${describe(scan)} · ${scan.milliseconds} ms',
      '',
      'Recent issues',
      if (issues.isEmpty) 'None recorded',
      ...issues.map(describe),
    ].join('\n');
  }
}

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key, required this.counts});
  final Map<String, int> counts;
  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  static const channel = MethodChannel('poliplay/diagnostics');
  late final Future<String> details = _load();
  Future<String> _load() async {
    await diagnosticLog.load();
    var version = 'Version unavailable';
    var device = Platform.operatingSystem;
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version} (build ${info.buildNumber})';
    } catch (_) {}
    if (Platform.isAndroid) {
      try {
        device = await channel.invokeMethod<String>('device') ?? device;
      } catch (_) {}
    }
    return 'PoliPlay $version\n$device';
  }

  Future<void> _send(String action, String report) async {
    try {
      if (action == 'share') {
        await channel.invokeMethod<void>('share', report);
        return;
      }
      if (action == 'copy') {
        await Clipboard.setData(ClipboardData(text: report));
      } else {
        final mobile = Platform.isAndroid || Platform.isIOS;
        final path = await FilePicker.platform.saveFile(
          fileName: 'PoliPlay-diagnostics.txt',
          bytes: mobile ? utf8.encode(report) : null,
        );
        if (path == null) return;
        if (!mobile) await File(path).writeAsString(report);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(action == 'copy' ? 'Report copied' : 'Report saved'),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Could not send the report. Try another option.'),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Diagnostics')),
      body: SafeArea(
        child: FutureBuilder<String>(
          future: details,
          builder: (_, snapshot) {
            if (!snapshot.hasData) {
              return const Center(child: DisplayLoading());
            }
            return ListenableBuilder(
              listenable: diagnosticLog,
              builder: (_, _) {
                final report = [
                  snapshot.data!,
                  'Window  ${media.size.width.round()} × ${media.size.height.round()} dp',
                  'Pixel ratio  ${media.devicePixelRatio.toStringAsFixed(2)}',
                  'Text scale  ${(media.textScaler.scale(16) / 16 * 100).round()}%',
                  for (final feature in media.displayFeatures)
                    '${feature.type.name} · ${feature.state.name} · ${feature.bounds}',
                  '',
                  'Library',
                  for (final entry in widget.counts.entries)
                    '${entry.key}  ${entry.value}',
                  '',
                  diagnosticLog.summary,
                ].join('\n');
                return Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 680),
                    child: ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        const Text(
                          'Review before sharing',
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'This report stays on your device until you copy, export or share it. It excludes filenames, paths, notes and device identifiers.',
                        ),
                        if (diagnosticLog.memoryOnly)
                          const Text(
                            'Some diagnostic history could not be read or saved.',
                          ),
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: SelectableText(
                              report,
                              style: const TextStyle(height: 1.5),
                            ),
                          ),
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (Platform.isAndroid)
                              FilledButton.icon(
                                onPressed: () => _send('share', report),
                                icon: const Icon(Icons.share),
                                label: const Text('Share report'),
                              ),
                            OutlinedButton(
                              onPressed: () => _send('export', report),
                              child: const Text('Export report'),
                            ),
                            TextButton(
                              onPressed: () => _send('copy', report),
                              child: const Text('Copy report'),
                            ),
                            TextButton(
                              onPressed: diagnosticLog.clear,
                              child: const Text('Clear history'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const Text(
                          'Reporting a problem? Include what you did, what you expected and what happened. Mention whether the phone was folded or unfolded.',
                        ),
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }
}
