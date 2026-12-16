import 'dart:convert';

import 'epub_scanner.dart';
import 'library_database.dart';
import 'media_scanner.dart';
import 'photo_scanner.dart';

class LibrarySnapshot {
  const LibrarySnapshot({
    required this.folderPath,
    required this.books,
    required this.photos,
    required this.mediaFiles,
  });

  final String? folderPath;
  final List<EpubBook> books;
  final List<LibraryPhoto> photos;
  final List<LibraryMediaFile> mediaFiles;
}

class LibraryStore {
  LibraryStore({LibraryDatabase? database}) : _db = database;
  final LibraryDatabase? _db;
  Future<LibraryDatabase> get database async =>
      _db ?? await LibraryDatabase.shared;

  Future<LibrarySnapshot?> load() async => (await database).run((db) {
    final decoded = LibraryDatabase.get(db, 'library');
    if (decoded == null) return null;
    for (final row in db.select(
      "SELECT kind,payload FROM items WHERE source='local' AND ordinal IS NOT NULL ORDER BY ordinal",
    )) {
      final key = switch (row['kind']) {
        'book' => 'books',
        'photo' => 'photos',
        _ => 'mediaFiles',
      };
      (decoded[key] ??= <dynamic>[]).add(jsonDecode(row['payload']));
    }
    final books = (decoded['books'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(
          (item) => EpubBook(
            path: item['path'] as String,
            title: item['title'] as String,
            author: item['author'] as String?,
            wordCount: (item['wordCount'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
    final photos = (decoded['photos'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(
          (item) => LibraryPhoto(
            path: item['path'] as String,
            name: item['name'] as String,
          ),
        )
        .toList();
    final mediaFiles = (decoded['mediaFiles'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(
          (item) => LibraryMediaFile(
            path: item['path'] as String,
            name: item['name'] as String,
            kind: MediaKind.values.byName(item['kind'] as String),
          ),
        )
        .toList();

    return LibrarySnapshot(
      folderPath: decoded['folderPath'] as String?,
      books: books,
      photos: photos,
      mediaFiles: mediaFiles,
    );
  });

  static Json _bookData(EpubBook book) => {
    'path': book.path,
    'title': book.title,
    'author': book.author,
    'wordCount': book.wordCount,
  };

  Future<void> updateBook(EpubBook book) async => (await database).run((db) {
    db.execute(
      "UPDATE items SET payload=? WHERE source='local' AND external_id=? AND kind='book'",
      [jsonEncode(_bookData(book)), book.path],
    );
  });

  Future<void> save(LibrarySnapshot snapshot) async =>
      (await database).run((db) {
        final data = {
          'folderPath': snapshot.folderPath,
          'books': snapshot.books.map(_bookData).toList(),
          'photos': snapshot.photos
              .map((photo) => {'path': photo.path, 'name': photo.name})
              .toList(),
          'mediaFiles': snapshot.mediaFiles
              .map(
                (media) => {
                  'path': media.path,
                  'name': media.name,
                  'kind': media.kind.name,
                },
              )
              .toList(),
        };
        LibraryDatabase.replaceIndex(db, data);
      });
}
