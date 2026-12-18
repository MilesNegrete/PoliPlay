import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'epub_scanner.dart';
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
  static const _channel = MethodChannel('poliplay/library');

  Future<File> _indexFile() async {
    final environment = Platform.environment;
    late final String basePath;

    if (Platform.isLinux) {
      basePath = environment['XDG_DATA_HOME'] ??
          '${environment['HOME'] ?? Directory.current.path}/.local/share';
    } else if (Platform.isMacOS) {
      basePath = '${environment['HOME'] ?? Directory.current.path}/Library/Application Support';
    } else if (Platform.isWindows) {
      basePath = environment['APPDATA'] ??
          '${environment['USERPROFILE'] ?? Directory.current.path}/AppData/Roaming';
    } else if (Platform.isAndroid) {
      basePath = (await getApplicationSupportDirectory()).path;
    } else {
      throw UnsupportedError('Persistent library storage is not configured for this platform.');
    }

    final directory = Directory('$basePath${Platform.pathSeparator}poliplay');
    await directory.create(recursive: true);
    return File('${directory.path}${Platform.pathSeparator}library.json');
  }

  Future<LibrarySnapshot?> load() async {
    final file = await _indexFile();
    if (!await file.exists()) return null;

    final decoded = jsonDecode(await file.readAsString());
    if (decoded is! Map<String, dynamic> || decoded['version'] != 1) {
      throw const FormatException('The saved library index has an unsupported format.');
    }

    final books = (decoded['books'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((item) => EpubBook(
              path: item['path'] as String,
              title: item['title'] as String,
              author: item['author'] as String?,
              wordCount: (item['wordCount'] as num?)?.toInt() ?? 0,
            ))
        .toList();
    final photos = (decoded['photos'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((item) => LibraryPhoto(path: item['path'] as String, name: item['name'] as String))
        .toList();
    final mediaFiles = (decoded['mediaFiles'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map((item) => LibraryMediaFile(
              path: item['path'] as String,
              name: item['name'] as String,
              kind: MediaKind.values.byName(item['kind'] as String),
            ))
        .toList();

    final snapshot = LibrarySnapshot(
      folderPath: decoded['folderPath'] as String?,
      books: books,
      photos: photos,
      mediaFiles: mediaFiles,
    );

    final bookmark = decoded['macOSBookmark'];
    if (Platform.isMacOS && bookmark is String) {
      try {
        final stale = await _channel.invokeMethod<bool>('restore', bookmark);
        if (stale == true) await save(snapshot);
      } on PlatformException {
        throw const FileSystemException(
          'Please select the library folder again to renew access.',
        );
      }
    }
    return snapshot;
  }

  Future<void> save(LibrarySnapshot snapshot) async {
    final file = await _indexFile();
    final data = {
      'version': 1,
      if (Platform.isMacOS && snapshot.folderPath != null)
        'macOSBookmark': await _channel.invokeMethod<String>(
          'bookmark',
          snapshot.folderPath,
        ),
      'folderPath': snapshot.folderPath,
      'books': snapshot.books
          .map((book) => {
                'path': book.path,
                'title': book.title,
                'author': book.author,
                'wordCount': book.wordCount,
              })
          .toList(),
      'photos': snapshot.photos
          .map((photo) => {'path': photo.path, 'name': photo.name})
          .toList(),
      'mediaFiles': snapshot.mediaFiles
          .map((media) => {
                'path': media.path,
                'name': media.name,
                'kind': media.kind.name,
              })
          .toList(),
    };
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(const JsonEncoder.withIndent('  ').convert(data), flush: true);
    if (await file.exists()) await file.delete();
    await temporary.rename(file.path);
  }
}
