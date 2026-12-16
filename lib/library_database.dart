import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart';

typedef Json = Map<String, dynamic>;

/// One queue per database, shared by the library, home screen and reader.
/// All SQL and large index conversions run off the UI isolate.
class LibraryDatabase {
  LibraryDatabase(this.directory, {this.legacyDirectory});
  final Directory directory;
  final Directory? legacyDirectory;
  static Future<LibraryDatabase>? _instance;
  static final _queues = <String, Future<void>>{};

  static Future<LibraryDatabase> get shared async {
    try {
      return await (_instance ??= _locate());
    } catch (_) {
      _instance = null;
      rethrow;
    }
  }

  static Future<LibraryDatabase> _locate() async {
    final support = await getApplicationSupportDirectory();
    final env = Platform.environment;
    final home = env['HOME'] ?? Directory.current.path;
    final base = Platform.isLinux
        ? env['XDG_DATA_HOME'] ?? '$home/.local/share'
        : Platform.isMacOS
        ? '$home/Library/Application Support'
        : Platform.isWindows
        ? env['APPDATA'] ??
              '${env['USERPROFILE'] ?? Directory.current.path}/AppData/Roaming'
        : null;
    return LibraryDatabase(
      support,
      legacyDirectory: base == null ? support : Directory('$base/poliplay'),
    );
  }

  Future<T> run<T>(T Function(Database) action) {
    final key = directory.absolute.path;
    final result = (_queues[key] ?? Future<void>.value()).then(
      (_) => Isolate.run(() => _execute(action)),
    );
    _queues[key] = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  T _execute<T>(T Function(Database) action) {
    directory.createSync(recursive: true);
    // The headless Linux runner has the runtime SONAME but no dev symlink.
    if (Platform.isLinux &&
        !DynamicLibrary.executable().providesSymbol(
          'sqlite3_flutter_libs_plugin_register_with_registrar',
        )) {
      open.overrideFor(
        OperatingSystem.linux,
        () => DynamicLibrary.open('libsqlite3.so.0'),
      );
    }
    final db = sqlite3.open('${directory.path}/poliplay.sqlite');
    try {
      db.execute(
        'PRAGMA foreign_keys=ON; PRAGMA busy_timeout=5000; BEGIN IMMEDIATE',
      );
      final version = db.userVersion;
      if (version == 0) {
        db.execute(_schema);
        final index = _legacy(
          File('${(legacyDirectory ?? directory).path}/library.json'),
        );
        if (index != null) replaceIndex(db, index);
        final reader = _legacy(File('${directory.path}/reader_state.json'));
        if (reader != null) {
          final positions = reader.remove('positions') as Json? ?? {};
          for (final entry in positions.entries) {
            saveAnchor(db, entry.key, entry.value as Json);
          }
          reader.remove('version');
          put(db, 'reader', reader);
        }
        db.userVersion = 1;
      } else if (version != 1) {
        throw FormatException('Unsupported PoliPlay database version $version');
      }
      final result = action(db);
      db.execute('COMMIT');
      return result;
    } finally {
      // Closing an uncommitted transaction rolls back even a partial import.
      db.dispose();
    }
  }

  static Json? _legacy(File file) {
    if (!file.existsSync()) return null;
    final value = jsonDecode(file.readAsStringSync());
    if (value is! Json || value['version'] != 1) {
      throw FormatException('Unsupported data in ${file.path}');
    }
    return value;
  }

  static Json? get(Database db, String key) {
    final rows = db.select('SELECT payload FROM metadata WHERE key=?', [key]);
    return rows.isEmpty ? null : jsonDecode(rows.single['payload']) as Json;
  }

  static void put(Database db, String key, Json value) => db.execute(
    'INSERT OR REPLACE INTO metadata VALUES (?,?)',
    [key, jsonEncode(value)],
  );

  static void replaceIndex(Database db, Json index) {
    put(db, 'library', {'folderPath': index['folderPath']});
    db.execute(
      "UPDATE items SET ordinal=NULL WHERE source='local' AND ordinal IS NOT NULL",
    );
    final upsert = db.prepare("""
      INSERT INTO items(source,external_id,kind,ordinal,payload)
      VALUES('local',?,?,?,?)
      ON CONFLICT(source,external_id) DO UPDATE SET
        ordinal=excluded.ordinal,payload=excluded.payload,kind=excluded.kind
    """);
    try {
      var order = 0;
      for (final group in ['books', 'photos', 'mediaFiles']) {
        for (final item in (index[group] as List? ?? []).cast<Json>()) {
          final kind = group == 'books'
              ? 'book'
              : group == 'photos'
              ? 'photo'
              : item['kind'] as String;
          upsert.execute([
            item['path'] as String,
            kind,
            order++,
            jsonEncode(item),
          ]);
        }
      }
    } finally {
      upsert.dispose();
    }
  }

  static void saveAnchor(Database db, String fingerprint, Json value) {
    db.execute(
      'INSERT INTO anchors(fingerprint,payload) VALUES(?,?) ON CONFLICT(fingerprint) DO UPDATE SET payload=excluded.payload WHERE anchors.payload<>excluded.payload',
      [fingerprint, jsonEncode(value)],
    );
  }

  static const _schema = """
    CREATE TABLE metadata(key TEXT PRIMARY KEY,payload TEXT NOT NULL);
    CREATE TABLE works(id INTEGER PRIMARY KEY);
    CREATE TABLE variants(id INTEGER PRIMARY KEY, original_work INTEGER NOT NULL REFERENCES works, work_id INTEGER NOT NULL REFERENCES works,
      kind TEXT NOT NULL CHECK(kind IN ('book','audiobook','music','video','photo')));
    CREATE TABLE items(id INTEGER PRIMARY KEY,source TEXT NOT NULL,external_id TEXT NOT NULL,
      kind TEXT NOT NULL, ordinal INTEGER, payload TEXT NOT NULL,
      variant_id INTEGER REFERENCES variants, UNIQUE(source,external_id));
    CREATE TRIGGER new_item AFTER INSERT ON items WHEN NEW.variant_id IS NULL BEGIN
      INSERT INTO works(id) VALUES(NULL);
      INSERT INTO variants(original_work,work_id,kind) VALUES(last_insert_rowid(),last_insert_rowid(),NEW.kind);
      UPDATE items SET variant_id=last_insert_rowid() WHERE id=NEW.id;
    END;
    CREATE TABLE anchors(fingerprint TEXT PRIMARY KEY,payload TEXT NOT NULL);
    CREATE TABLE editions(variant_id INTEGER PRIMARY KEY REFERENCES variants,fingerprint TEXT NOT NULL);
    CREATE TABLE history(id INTEGER PRIMARY KEY, fingerprint TEXT, recording INTEGER REFERENCES variants,
      payload TEXT NOT NULL, saved_at TEXT DEFAULT CURRENT_TIMESTAMP,
      CHECK((fingerprint IS NULL) != (recording IS NULL)));
    CREATE TRIGGER first_anchor AFTER INSERT ON anchors BEGIN
      INSERT INTO history(fingerprint,payload) VALUES(NEW.fingerprint,NEW.payload);
    END;
    CREATE TRIGGER changed_anchor AFTER UPDATE ON anchors BEGIN
      INSERT INTO history(fingerprint,payload) VALUES(NEW.fingerprint,NEW.payload);
    END;
    CREATE INDEX text_history ON history(fingerprint,id);
    CREATE INDEX audio_history ON history(recording,id);
    CREATE TABLE annotations(id INTEGER PRIMARY KEY,variant_id INTEGER NOT NULL REFERENCES variants,
      kind TEXT NOT NULL, payload TEXT NOT NULL);
    CREATE TABLE alignments(edition INTEGER REFERENCES variants, recording INTEGER REFERENCES variants,
      text_version TEXT NOT NULL,audio_version TEXT NOT NULL,payload TEXT NOT NULL,
      PRIMARY KEY(edition,recording));
  """;
}
