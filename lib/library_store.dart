import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'android_library.dart';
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

  factory LibrarySnapshot.fromJson(Map<String, dynamic> decoded) {
    final books = (decoded['books'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(
          (item) => EpubBook(
            path: item['path'] as String,
            title: item['title'] as String,
            author: item['author'] as String?,
            format: item['format'] ?? 'epub',
            fields: Map<String, String>.from(item['fields'] ?? {}),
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
            folder: item['folder'] as String?,
            kind: MediaKind.values.byName(item['kind'] as String),
            title: item['title'] as String?,
            artist: item['artist'] as String?,
            album: item['album'] as String?,
            number: item['number'] as int? ?? 0,
            indexed: item['indexed'] == true,
          ),
        )
        .toList();

    return LibrarySnapshot(
      folderPath: decoded['folderPath'] as String?,
      books: books,
      photos: photos,
      mediaFiles: mediaFiles,
    );
  }

  Map<String, dynamic> toJson() => {
    'folderPath': folderPath,
    'books': books
        .map(
          (book) => {
            'path': book.path,
            'title': book.title,
            'author': book.author,
            'format': book.format,
            'fields': book.fields,
            'wordCount': book.wordCount,
          },
        )
        .toList(),
    'photos': photos
        .map((photo) => {'path': photo.path, 'name': photo.name})
        .toList(),
    'mediaFiles': mediaFiles
        .map(
          (media) => {
            'path': media.path,
            'name': media.name,
            'kind': media.kind.name,
            if (media.folder != null) 'folder': media.folder,
            if (media.indexed) ...{
              'indexed': true,
              'title': media.title,
              'artist': media.artist,
              'album': media.album,
              'number': media.number,
            },
          },
        )
        .toList(),
  };
}

class AndroidLibraryIndex {
  const AndroidLibraryIndex([this.folders = const []]);

  final List<LibrarySnapshot> folders;

  factory AndroidLibraryIndex.fromJson(Map<String, dynamic> data) {
    return switch (data['version']) {
      1 => AndroidLibraryIndex([LibrarySnapshot.fromJson(data)]),
      2 => AndroidLibraryIndex([
        for (final folder in data['folders'] as List<dynamic>)
          LibrarySnapshot.fromJson(folder as Map<String, dynamic>),
      ]),
      _ => throw const FormatException(
        'The saved library index has an unsupported format.',
      ),
    };
  }

  Map<String, dynamic> toJson() => {
    'version': 2,
    'folders': [for (final folder in folders) folder.toJson()],
  };

  AndroidLibraryIndex replacingFolder(LibrarySnapshot scanned) =>
      AndroidLibraryIndex([
        for (final folder in folders)
          if (folder.folderPath != scanned.folderPath) folder,
        scanned,
      ]);

  AndroidLibraryIndex replacingBook(EpubBook book) => AndroidLibraryIndex([
    for (final folder in folders)
      LibrarySnapshot(
        folderPath: folder.folderPath,
        books: [
          for (final existing in folder.books)
            if (AndroidLibrary.documentKey(existing.path) ==
                AndroidLibrary.documentKey(book.path))
              EpubBook(
                path: existing.path,
                title: book.title,
                author: book.author,
                fields: book.fields,
                format: book.format,
                wordCount: book.wordCount,
              )
            else
              existing,
        ],
        photos: folder.photos,
        mediaFiles: folder.mediaFiles,
      ),
  ]);

  LibrarySnapshot get library => LibrarySnapshot(
    folderPath: folders.lastOrNull?.folderPath,
    books: _unique(
      folders.expand((folder) => folder.books),
      (book) => book.path,
    ),
    photos: _unique(
      folders.expand((folder) => folder.photos),
      (photo) => photo.path,
    ),
    mediaFiles: _unique(
      folders.expand((folder) => folder.mediaFiles),
      (file) => file.path,
    ),
  );

  List<T> _unique<T>(Iterable<T> entries, String Function(T) source) => {
    for (final entry in entries)
      AndroidLibrary.documentKey(source(entry)): entry,
  }.values.toList();
}

class LibraryStore {
  LibraryStore({this.directory});
  final Directory? directory;
  static const _channel = MethodChannel('poliplay/library');
  Future<void> _writes = Future.value();

  Future<File> _indexFile() async {
    final environment = Platform.environment;
    late final String basePath;

    if (directory != null) {
      basePath = directory!.path;
    } else if (Platform.isLinux) {
      basePath =
          environment['XDG_DATA_HOME'] ??
          '${environment['HOME'] ?? Directory.current.path}/.local/share';
    } else if (Platform.isMacOS) {
      basePath =
          '${environment['HOME'] ?? Directory.current.path}/Library/Application Support';
    } else if (Platform.isWindows) {
      basePath =
          environment['APPDATA'] ??
          '${environment['USERPROFILE'] ?? Directory.current.path}/AppData/Roaming';
    } else if (Platform.isAndroid || Platform.isIOS) {
      basePath = (await getApplicationSupportDirectory()).path;
    } else {
      throw UnsupportedError(
        'Persistent library storage is not configured for this platform.',
      );
    }

    final folder = Directory('$basePath${Platform.pathSeparator}poliplay');
    await folder.create(recursive: true);
    return File('${folder.path}${Platform.pathSeparator}library.json');
  }

  Future<File> organizationFile() async {
    final folder = (await _indexFile()).parent;
    return File('${folder.path}${Platform.pathSeparator}organization.json');
  }

  Future<File> videoFile() async {
    final folder = (await _indexFile()).parent;
    return File('${folder.path}${Platform.pathSeparator}videos.json');
  }

  Future<File> audiobookFile() async {
    final folder = (await _indexFile()).parent;
    return File('${folder.path}${Platform.pathSeparator}audiobooks.json');
  }

  Future<File> musicFile() async {
    final folder = (await _indexFile()).parent;
    return File('${folder.path}${Platform.pathSeparator}music.json');
  }

  Future<Map<String, dynamic>?> _readIndex() async {
    final file = await _indexFile();
    if (!await file.exists()) return null;
    final data = jsonDecode(await file.readAsString());
    if (data is Map<String, dynamic>) return data;
    throw const FormatException(
      'The saved library index has an unsupported format.',
    );
  }

  Future<AndroidLibraryIndex> loadAndroid() async {
    final data = await _readIndex();
    return data == null
        ? const AndroidLibraryIndex()
        : AndroidLibraryIndex.fromJson(data);
  }

  Future<LibrarySnapshot?> load() async {
    final data = await _readIndex();
    if (data == null) return null;
    if (data['version'] != 1) {
      throw const FormatException(
        'The saved library index has an unsupported format.',
      );
    }
    final snapshot = LibrarySnapshot.fromJson(data);
    final bookmark = data['macOSBookmark'];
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

  Future<void> saveAndroid(AndroidLibraryIndex index) =>
      _writeIndex(() async => index.toJson());

  Future<void> save(LibrarySnapshot snapshot) => _writeIndex(
    () async => {
      'version': 1,
      if (Platform.isMacOS && snapshot.folderPath != null)
        'macOSBookmark': await _channel.invokeMethod<String>(
          'bookmark',
          snapshot.folderPath,
        ),
      ...snapshot.toJson(),
    },
  );

  Future<void> _writeIndex(Future<Map<String, dynamic>> Function() data) {
    final write = _writes.then((_) async {
      final file = await _indexFile();
      final temporary = File('${file.path}.tmp');
      await temporary.writeAsString(
        const JsonEncoder.withIndent('  ').convert(await data()),
        flush: true,
      );
      await temporary.rename(file.path);
    });
    _writes = write.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return write;
  }
}
