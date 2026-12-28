import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import 'organization.dart';
import 'audiobooks.dart';
import 'book_match.dart';
import 'media_serial.dart';
import 'epub_scanner.dart';
import 'media_scanner.dart';
import 'notes_library.dart';
import 'photo_scanner.dart';

typedef Metadata = Map<String, String>;

/// Only local identifiers are eligible for import. The database cannot
/// designate files to open or write.
class Catalog {
  final Organization org;
  final items = <String, Metadata>{};
  final _linkedBooks = <String, String>{};
  final _prefixes = <String, String>{};
  Future<void> prepareSerials() async {
    for (final entry in _prefixes.entries) {
      final fingerprint = await mediaFingerprint(
        entry.key.substring(entry.key.indexOf(':') + 1),
      );
      if (fingerprint == null) continue;
      items[entry.key]!.addAll({
        'Serial': mediaSerial(entry.value, fingerprint),
        'Fingerprint': fingerprint,
      });
    }
    for (final link in _linkedBooks.entries) {
      final serial = items[link.value]?['Serial'];
      if (serial != null) items[link.key]?['LinkedBookSerial'] = serial;
    }
  }

  Catalog(
    this.org,
    List<EpubBook> books,
    List<LibraryMediaFile> media,
    List<LibraryPhoto> photos,
    List<NoteEntry> notes,
    bool Function(LibraryMediaFile) audiobook, {
    AudioShelf? shelf,
  }) {
    void add(String kind, String path, Metadata fields) {
      final key = '$kind:$path';
      items[key] = {...fields, 'Shelf': '', ...?org.data[key]};
    }

    for (final b in books) {
      _prefixes['books:${b.path}'] = bookPrefix(
        org.book(b).fields['identifier'],
      );
      add('books', b.path, {
        'Title': b.title,
        'Author': b.author ?? '',
        'Series': b.fields['series'] ?? '',
        'order': b.fields['seriesIndex'] ?? '',
        'fields': jsonEncode(b.fields),
        'format': b.format,
        'words': '${b.wordCount}',
      });
    }
    for (final f in media) {
      final kind = f.kind == MediaKind.video
          ? 'video'
          : audiobook(f)
          ? 'audiobooks'
          : 'music';
      final key = '$kind:${f.path}';
      _prefixes[key] = kind == 'audiobooks'
          ? 'B'
          : mediaPrefix(f, org.data[key]);
      if (f.kind == MediaKind.video) {
        add('video', f.path, {'Title': f.name});
      } else {
        add(kind, f.path, {
          'Title': f.displayName,
          'Artist': f.artist ?? '',
          'Album': f.album ?? '',
          'track': '${f.number}',
        });
      }
    }
    if (shelf != null) {
      final editions = {
        for (final book in books) editionKey(book): 'books:${book.path}',
      };
      for (final recording in shelf.books(media)) {
        final linked = editions[shelf.links.linked[recording.id]];
        final prefix = bookPrefix(
          shelf.links.details[recording.id]?['identifier'],
        );
        for (final file in recording.files) {
          final key = 'audiobooks:${file.path}';
          _prefixes[key] = prefix;
          if (linked != null) _linkedBooks[key] = linked;
        }
      }
    }
    for (final p in photos) {
      _prefixes['pictures:${p.path}'] = 'O';
      add('pictures', p.path, {'Title': p.name});
    }
    for (final n in notes) {
      add('notes', n.book.edition, {'Title': n.book.title});
    }
  }
  static const columns = [
    'Title',
    'Author',
    'Series',
    'order',
    'Shelf',
    'Artist',
    'Album',
    'track',
    'fields',
    'format',
    'words',
  ];
  void exportTo(String path) {
    final db = sqlite3.open(path);
    try {
      db.execute('PRAGMA user_version=1');
      db.execute(
        'CREATE TABLE catalog(kind TEXT NOT NULL,path TEXT NOT NULL,${columns.map((c) => '"$c" TEXT').join(',')},Serial TEXT, Fingerprint TEXT,LinkedBookSerial TEXT,original TEXT NOT NULL, PRIMARY KEY(kind,path))',
      );
      db.execute('BEGIN');
      final insert = db.prepare(
        'INSERT INTO catalog VALUES(${List.filled(columns.length + 6, '?').join(',')})',
      );
      try {
        for (final e in items.entries) {
          final i = e.key.indexOf(':');
          insert.execute([
            e.key.substring(0, i),
            e.key.substring(i + 1),
            for (final c in columns) e.value[c],
            e.value['Serial'],
            e.value['Fingerprint'],
            e.value['LinkedBookSerial'],
            jsonEncode(e.value),
          ]);
        }
      } finally {
        insert.close();
      }
      db.execute('COMMIT');
    } finally {
      db.close();
    }
  }

  Map<String, Metadata> edits(String path) {
    final db = sqlite3.open(path, mode: OpenMode.readOnly);
    final changes = <String, Metadata>{};
    try {
      db.execute('PRAGMA trusted_schema=OFF');
      if (db.userVersion != 1 ||
          db
                  .select("SELECT type FROM sqlite_schema WHERE name='catalog'")
                  .singleOrNull?['type'] !=
              'table') {
        throw const FormatException('Choose a PoliPlay catalog export.');
      }
      final matches = <String, List<String>>{};
      for (final e in items.entries) {
        final fingerprint = e.value['Fingerprint'];
        if (fingerprint != null) {
          (matches["${e.key.split(':').first}:$fingerprint"] ??= []).add(e.key);
        }
      }
      for (final row in db.select(
        'SELECT kind,path,original,${columns.map((c) => '"$c"').join(',')} FROM catalog',
      )) {
        var key = "${row['kind']}:${row['path']}";
        final original = Map<String, String>.from(jsonDecode(row['original']));
        final fingerprint = original['Fingerprint'];
        if (fingerprint != null && items[key]?['Fingerprint'] != fingerprint) {
          final match = matches["${row['kind']}:$fingerprint"]?.singleOrNull;
          if (match == null) continue;
          key = match;
        }
        final current = items[key];
        if (current == null) continue;
        for (final field in current.keys) {
          if (!columns.contains(field) ||
              field == 'format' ||
              field == 'words') {
            continue;
          }
          final value = row[field] as String? ?? '';
          if (value == original[field] || value == current[field]) continue;
          if (current[field] != original[field]) {
            throw FormatException(
              'Conflicting $field for $key. Export a fresh copy.',
            );
          }
          if (field == 'Title' && value.trim().isEmpty) {
            throw FormatException('Empty title for $key');
          }
          if (field == 'fields') Map<String, String>.from(jsonDecode(value));
          if (field == 'track' && (int.tryParse(value) ?? -1) < 0) {
            throw FormatException('Invalid track for $key');
          }
          if (field == 'order' &&
              value.isNotEmpty &&
              num.tryParse(value)?.isFinite != true) {
            throw FormatException('Invalid series order for $key');
          }
          (changes[key] ??= {})[field] = value;
        }
      }
      return changes;
    } finally {
      db.close();
    }
  }
}
