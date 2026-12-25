import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class SavedReaderState {
  const SavedReaderState({
    required this.settings,
    required this.positions,
    required this.wordsByDay,
    required this.lastSelected,
    required this.statsPeriod,
  });

  final Map<String, dynamic> settings;
  final Map<String, dynamic> positions;
  final Map<String, dynamic> wordsByDay;
  final Map<String, dynamic>? lastSelected;
  final String statsPeriod;
}

class ReaderStateStore {
  ReaderStateStore({this.directory});
  final Directory? directory;

  // Home, EPUB and PDF each have a store but update the same JSON document.
  static Future<void> _writeQueue = Future<void>.value();

  Future<File> _file() async {
    final directory = this.directory ?? await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    return File('${directory.path}${Platform.pathSeparator}reader_state.json');
  }

  Future<SavedReaderState> load() async {
    try {
      await _writeQueue;
      final file = await _file();
      if (!await file.exists()) return _emptyState();

      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic> || decoded['version'] != 1) {
        return _emptyState();
      }
      return SavedReaderState(
        settings: decoded['settings'] is Map
            ? Map<String, dynamic>.from(decoded['settings'] as Map)
            : const {},
        positions: decoded['positions'] is Map
            ? Map<String, dynamic>.from(decoded['positions'] as Map)
            : const {},
        wordsByDay: decoded['wordsByDay'] is Map
            ? Map<String, dynamic>.from(decoded['wordsByDay'] as Map)
            : const {},
        lastSelected: decoded['lastSelected'] is Map
            ? Map<String, dynamic>.from(decoded['lastSelected'] as Map)
            : null,
        statsPeriod: decoded['statsPeriod'] is String
            ? decoded['statsPeriod'] as String
            : 'week',
      );
    } catch (_) {
      return _emptyState();
    }
  }

  SavedReaderState _emptyState() => const SavedReaderState(
    settings: {},
    positions: {},
    wordsByDay: {},
    lastSelected: null,
    statsPeriod: 'week',
  );

  Future<void> moveBooks(Map<String, String> paths) => _update((data) {
    final item = data['lastSelected'];
    if (item is Map &&
        item['kind'] == 'book' &&
        paths.containsKey(item['path'])) {
      item['path'] = paths[item['path']];
    }
    final positions = data['positions'];
    if (positions is Map) {
      for (final entry in paths.entries) {
        final old = positions.remove('pdf:${entry.key}');
        if (old != null) positions['pdf:${entry.value}'] = old;
      }
    }
  });

  Future<void> saveSettings(Map<String, Object?> settings) =>
      _update((data) => data['settings'] = settings);

  Future<void> savePosition(
    String fingerprint,
    Map<String, Object?> position, {
    required double progress,
  }) => _update((data) {
    final positions = data['positions'] is Map
        ? Map<String, dynamic>.from(data['positions'] as Map)
        : <String, dynamic>{};
    positions[fingerprint] = {'position': position, 'progress': progress};
    data['positions'] = positions;
  });

  Future<void> recordWordsRead(int count) {
    if (count <= 0) return Future<void>.value();
    final now = DateTime.now();
    final day =
        '${now.year.toString().padLeft(4, '0')}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    return _update((data) {
      final wordsByDay = data['wordsByDay'] is Map
          ? Map<String, dynamic>.from(data['wordsByDay'] as Map)
          : <String, dynamic>{};
      final existing = wordsByDay[day];
      wordsByDay[day] = (existing is num ? existing.toInt() : 0) + count;
      data['wordsByDay'] = wordsByDay;
    });
  }

  Future<void> clearFolderSelection(String tree) => _update((data) {
    final item = data['lastSelected'];
    if (item is Map &&
        item['path'] is String &&
        (item['path'] as String).startsWith('$tree/document/')) {
      data.remove('lastSelected');
    }
  });

  Future<void> saveLastSelected(Map<String, Object?> item) =>
      _update((data) => data['lastSelected'] = item);

  Future<void> saveStatsPeriod(String period) =>
      _update((data) => data['statsPeriod'] = period);

  Future<void> _update(void Function(Map<String, dynamic>) update) {
    final operation = _writeQueue.then((_) => _performUpdate(update));
    _writeQueue = operation.catchError((Object _) {});
    return operation;
  }

  Future<void> _performUpdate(
    void Function(Map<String, dynamic>) update,
  ) async {
    final file = await _file();
    final data = <String, dynamic>{
      'version': 1,
      'settings': <String, dynamic>{},
      'positions': <String, dynamic>{},
      'wordsByDay': <String, dynamic>{},
      'statsPeriod': 'week',
    };
    if (await file.exists()) {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic> || decoded['version'] != 1) {
        throw const FormatException(
          'Unsupported reader state. Original file preserved.',
        );
      }
      data.addAll(decoded);
    }
    update(data);

    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(
      const JsonEncoder.withIndent('  ').convert(data),
      flush: true,
    );
    // A failed replacement must leave the last good state intact.
    await temporary.rename(file.path);
  }
}
