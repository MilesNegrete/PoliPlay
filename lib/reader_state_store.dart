import 'dart:convert';

import 'library_database.dart';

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
  ReaderStateStore({LibraryDatabase? database}) : _db = database;
  final LibraryDatabase? _db;
  Future<LibraryDatabase> get database async =>
      _db ?? await LibraryDatabase.shared;

  Future<SavedReaderState> load({bool includePositions = true}) async {
    try {
      return await (await database).run((db) {
        final decoded =
            LibraryDatabase.get(db, 'reader') ?? <String, dynamic>{};
        if (includePositions) {
          decoded['positions'] = {
            for (final row in db.select('SELECT * FROM anchors'))
              row['fingerprint'] as String: jsonDecode(row['payload']),
          };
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
      });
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

  Future<void> saveSettings(Map<String, Object?> settings) =>
      _update((data) => data['settings'] = settings);

  Future<Json?> openEdition(String path, String fingerprint) async =>
      (await database).run((db) {
        db.execute(
          "INSERT OR REPLACE INTO editions SELECT variant_id,? FROM items WHERE source='local' AND external_id=? AND kind='book'",
          [fingerprint, path],
        );
        final rows = db.select(
          'SELECT payload FROM anchors WHERE fingerprint=?',
          [fingerprint],
        );
        return rows.isEmpty ? null : jsonDecode(rows.single['payload']) as Json;
      });

  Future<void> savePosition(
    String fingerprint,
    Json position, {
    required double progress,
  }) async => (await database).run(
    (db) => LibraryDatabase.saveAnchor(db, fingerprint, {
      'position': position,
      'progress': progress,
    }),
  );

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

  Future<void> saveLastSelected(Map<String, Object?> item) =>
      _update((data) => data['lastSelected'] = item);

  Future<void> saveStatsPeriod(String period) =>
      _update((data) => data['statsPeriod'] = period);

  Future<void> _update(void Function(Json) update) async =>
      (await database).run((db) {
        final data = LibraryDatabase.get(db, 'reader') ?? <String, dynamic>{};
        update(data);
        LibraryDatabase.put(db, 'reader', data);
      });
}
