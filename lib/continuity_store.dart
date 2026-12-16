import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import 'library_database.dart';

typedef MediaIdentity = ({int sourceItem, int variant, int work, String kind});

enum AnnotationKind { bookmark, highlight, clip, note }

/// A link groups editions without moving their positions or annotations.
class ContinuityStore {
  ContinuityStore(this.database);
  final LibraryDatabase database;

  Future<MediaIdentity?> identify(
    String externalId, {
    String source = 'local',
  }) => database.run((db) {
    final rows = db.select(
      '''SELECT i.id,i.variant_id,v.work_id,v.kind FROM items i
        JOIN variants v ON v.id=i.variant_id WHERE i.source=? AND i.external_id=?''',
      [source, externalId],
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return (
      sourceItem: row['id'] as int,
      variant: row['variant_id'] as int,
      work: row['work_id'] as int,
      kind: row['kind'] as String,
    );
  });

  static int _work(Database db, int id, String kind) {
    final rows = db.select(
      'SELECT work_id FROM variants WHERE id=? AND kind=?',
      [id, kind],
    );
    if (rows.isEmpty) throw ArgumentError('Expected $kind variant $id');
    return rows.single['work_id'] as int;
  }

  Future<void> link(int edition, int recording) => database.run((db) {
    final work = _work(db, edition, 'book');
    final previous = _work(db, recording, 'audiobook');
    if (previous == work) return;
    if (db.select("SELECT 1 FROM variants WHERE work_id=? AND kind='book'", [
      previous,
    ]).isNotEmpty) {
      throw StateError('Unlink the existing edition first');
    }
    db.execute('UPDATE variants SET work_id=? WHERE id=?', [work, recording]);
  });

  Future<void> unlink(int recording) => database.run((db) {
    final work = _work(db, recording, 'audiobook');
    if (db.select("SELECT 1 FROM variants WHERE work_id=? AND kind='book'", [
      work,
    ]).isEmpty) {
      return;
    }
    db.execute('UPDATE variants SET work_id=original_work WHERE id=?', [
      recording,
    ]);
  });

  Future<void> saveOffset(int recording, Duration offset) => database.run((db) {
    _work(db, recording, 'audiobook');
    if (offset.isNegative) throw ArgumentError.value(offset);
    db.execute('INSERT INTO history(recording,payload) VALUES(?,?)', [
      recording,
      jsonEncode({'offsetMs': offset.inMilliseconds}),
    ]);
  });

  Future<List<Json>> history(int variant) => database.run(
    (db) => db
        .select(
          '''
    SELECT payload FROM history WHERE recording=? OR fingerprint=(
      SELECT fingerprint FROM editions WHERE variant_id=?
    ) ORDER BY id DESC''',
          [variant, variant],
        )
        .map((r) => jsonDecode(r['payload']) as Json)
        .toList(),
  );

  Future<int> annotate(int variant, AnnotationKind kind, Json payload) =>
      database.run((db) {
        db.execute(
          'INSERT INTO annotations(variant_id,kind,payload) VALUES(?,?,?)',
          [variant, kind.name, jsonEncode(payload)],
        );
        return db.lastInsertRowId;
      });

  Future<List<Json>> annotations(int variant) => database.run(
    (db) => db
        .select('SELECT * FROM annotations WHERE variant_id=? ORDER BY id', [
          variant,
        ])
        .map<Json>(
          (r) => {
            'id': r['id'],
            'kind': r['kind'],
            'payload': jsonDecode(r['payload']),
          },
        )
        .toList(),
  );

  Future<void> saveAlignment(
    int edition,
    int recording,
    String textVersion,
    String audioVersion,
    Json map,
  ) => database.run((db) {
    if (_work(db, edition, 'book') != _work(db, recording, 'audiobook')) {
      throw StateError('Unlinked editions');
    }
    db.execute('INSERT OR REPLACE INTO alignments VALUES(?,?,?,?,?)', [
      edition,
      recording,
      textVersion,
      audioVersion,
      jsonEncode(map),
    ]);
  });

  Future<Json?> alignment(
    int edition,
    int recording,
    String textVersion,
    String audioVersion,
  ) => database.run((db) {
    if (_work(db, edition, 'book') != _work(db, recording, 'audiobook')) {
      return null;
    }
    final rows = db.select(
      'SELECT payload FROM alignments WHERE edition=? AND recording=? AND text_version=? AND audio_version=?',
      [edition, recording, textVersion, audioVersion],
    );
    return rows.isEmpty ? null : jsonDecode(rows.single['payload']) as Json;
  });
}
