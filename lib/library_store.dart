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
        .where(
          (item) => !isIgnoredLibrarySidecar(item['path'] as String? ?? ''),
        )
        .map(
          (item) => EpubBook(
            path: item['path'] as String,
            title: item['title'] as String,
            author: item['author'] as String?,
            format: item['format'] ?? 'epub',
            fields: Map<String, String>.from(item['fields'] ?? {}),
            wordCount: (item['wordCount'] as num?)?.toInt() ?? 0,
            size: (item['size'] as num?)?.toInt() ?? 0,
            modified: (item['modified'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
    final photos = (decoded['photos'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where(
          (item) => !isIgnoredLibrarySidecar(
            item['path'] as String? ?? item['name'] as String? ?? '',
          ),
        )
        .map(
          (item) => LibraryPhoto(
            path: item['path'] as String,
            name: item['name'] as String,
            size: (item['size'] as num?)?.toInt() ?? 0,
            modified: (item['modified'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
    final mediaFiles = (decoded['mediaFiles'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .where(
          (item) => !isIgnoredLibrarySidecar(
            item['path'] as String? ?? item['name'] as String? ?? '',
          ),
        )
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
            size: (item['size'] as num?)?.toInt() ?? 0,
            modified: (item['modified'] as num?)?.toInt() ?? 0,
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

  LibrarySnapshot merging(LibrarySnapshot incoming) {
    List<T> merge<T>(
      List<T> current,
      List<T> extra,
      String Function(T item) path,
    ) {
      final byPath = {for (final item in current) path(item): item};
      for (final item in extra) {
        byPath[path(item)] = item;
      }
      return byPath.values.toList()..sort(
        (a, b) => path(a).toLowerCase().compareTo(path(b).toLowerCase()),
      );
    }

    return LibrarySnapshot(
      folderPath: incoming.folderPath ?? folderPath,
      books: merge(books, incoming.books, (book) => book.path),
      photos: merge(photos, incoming.photos, (photo) => photo.path),
      mediaFiles: merge(mediaFiles, incoming.mediaFiles, (file) => file.path),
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
            if (book.size > 0) 'size': book.size,
            if (book.modified > 0) 'modified': book.modified,
          },
        )
        .toList(),
    'photos': photos
        .map(
          (photo) => {
            'path': photo.path,
            'name': photo.name,
            if (photo.size > 0) 'size': photo.size,
            if (photo.modified > 0) 'modified': photo.modified,
          },
        )
        .toList(),
    'mediaFiles': mediaFiles
        .map(
          (media) => {
            'path': media.path,
            'name': media.name,
            'kind': media.kind.name,
            if (media.folder != null) 'folder': media.folder,
            if (media.size > 0) 'size': media.size,
            if (media.modified > 0) 'modified': media.modified,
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

  AndroidLibraryIndex withoutItems(Set<String> paths) {
    final keys = paths.map(AndroidLibrary.documentKey).toSet();
    bool keep(String path) => !keys.contains(AndroidLibrary.documentKey(path));
    return AndroidLibraryIndex([
      for (final folder in folders)
        LibrarySnapshot(
          folderPath: folder.folderPath,
          books: folder.books.where((b) => keep(b.path)).toList(),
          photos: folder.photos.where((p) => keep(p.path)).toList(),
          mediaFiles: folder.mediaFiles.where((m) => keep(m.path)).toList(),
        ),
    ]);
  }

  AndroidLibraryIndex withoutFolder(String path) => AndroidLibraryIndex(
    folders.where((folder) => folder.folderPath != path).toList(),
  );

  AndroidLibraryIndex replacingFolder(LibrarySnapshot scanned) =>
      AndroidLibraryIndex([
        for (final folder in folders)
          if (folder.folderPath != scanned.folderPath) folder,
        scanned,
      ]);

  AndroidLibraryIndex mergingFolder(LibrarySnapshot partial) {
    for (final folder in folders) {
      if (folder.folderPath == partial.folderPath) {
        return replacingFolder(folder.merging(partial));
      }
    }
    return replacingFolder(partial);
  }

  AndroidLibraryIndex replacingBook(EpubBook book) => AndroidLibraryIndex([
    for (final folder in folders)
      LibrarySnapshot(
        folderPath: folder.folderPath,
        books: [
          for (final existing in folder.books)
            if (AndroidLibrary.documentKey(existing.path) ==
                AndroidLibrary.documentKey(book.path))
              existing.copyWith(
                title: book.title,
                author: book.author,
                fields: book.fields,
                format: book.format,
                wordCount: book.wordCount,
                size: book.size,
                modified: book.modified,
              )
            else
              existing,
        ],
        photos: folder.photos,
        mediaFiles: folder.mediaFiles,
      ),
  ]);

  AndroidLibraryIndex relocatingBooks(Map<String, String> paths) =>
      AndroidLibraryIndex([
        for (final folder in folders)
          LibrarySnapshot(
            folderPath: folder.folderPath,
            books: [
              for (final book in folder.books)
                if (paths[book.path] case final path?)
                  book.copyWith(path: path)
                else
                  book,
            ],
            photos: folder.photos,
            mediaFiles: folder.mediaFiles,
          ),
      ]);

  AndroidLibraryIndex replacingMedia(List<LibraryMediaFile> files) {
    final byPath = {for (final file in files) file.path: file};
    return AndroidLibraryIndex([
      for (final folder in folders)
        LibrarySnapshot(
          folderPath: folder.folderPath,
          books: folder.books,
          photos: folder.photos,
          mediaFiles: [
            for (final file in folder.mediaFiles) byPath[file.path] ?? file,
          ],
        ),
    ]);
  }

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

  Future<File> pairFile() async {
    if (Platform.isAndroid) {
      const channel = MethodChannel('poliplay/android_library');
      final path = await channel.invokeMethod<String>('pairFile');
      if (path != null) return File(path);
    }
    final folder = (await _indexFile()).parent;
    return File('${folder.path}${Platform.pathSeparator}paired-devices.json');
  }

  Future<File> syncUsersFile() async {
    final folder = (await _indexFile()).parent;
    return File('${folder.path}${Platform.pathSeparator}sync-users.json');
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

  Future<AndroidLibraryIndex> loadAndroid() => loadIndex();

  Future<AndroidLibraryIndex> loadIndex() async {
    final data = await _readIndex();
    if (data == null) return const AndroidLibraryIndex();
    final index = AndroidLibraryIndex.fromJson(data);
    if (Platform.isMacOS) {
      final stale = await restoreMacOSAccess(index, data: data);
      if (stale) await saveIndex(index);
    }
    return index;
  }

  Future<LibrarySnapshot?> load() async {
    final index = await loadIndex();
    return index.folders.isEmpty ? null : index.library;
  }

  Future<void> saveAndroid(AndroidLibraryIndex index) => saveIndex(index);

  Future<void> saveIndex(AndroidLibraryIndex index) => _writeIndex(() async {
    final previous = await _readIndex();
    return {
      ...index.toJson(),
      if (Platform.isMacOS)
        'macOSBookmarks': await _macOSBookmarks(index, previous),
    };
  });

  Future<void> save(LibrarySnapshot snapshot) =>
      saveIndex(AndroidLibraryIndex([snapshot]));

  Future<bool> restoreMacOSAccess(
    AndroidLibraryIndex index, {
    Map<String, dynamic>? data,
  }) async {
    if (!Platform.isMacOS) return false;
    final bookmarks = _savedBookmarks(data ?? await _readIndex());
    var stale = false;
    for (final folder in index.folders) {
      final path = folder.folderPath;
      final bookmark = path == null ? null : bookmarks[path];
      if (bookmark == null) continue;
      try {
        if (await _channel.invokeMethod<bool>('restore', bookmark) == true) {
          stale = true;
        }
      } catch (_) {
        // Keep the saved entries. The folder stays unavailable until reconnect.
      }
    }
    return stale;
  }

  Future<void> releaseMacOSAccess(String path) async {
    if (!Platform.isMacOS) return;
    try {
      await _channel.invokeMethod<void>('release', path);
    } catch (_) {
      // The originals stay in place even if the bookmark is already gone.
    }
  }

  Map<String, String> _savedBookmarks(Map<String, dynamic>? data) {
    if (data == null) return {};
    final saved = data['macOSBookmarks'];
    if (saved is Map) {
      return {
        for (final entry in saved.entries)
          if (entry.key is String && entry.value is String)
            entry.key as String: entry.value as String,
      };
    }
    final bookmark = data['macOSBookmark'];
    final path = data['folderPath'];
    if (bookmark is String && path is String) return {path: bookmark};
    return {};
  }

  Future<Map<String, String>> _macOSBookmarks(
    AndroidLibraryIndex index,
    Map<String, dynamic>? previous,
  ) async {
    final bookmarks = _savedBookmarks(previous);
    for (final folder in index.folders) {
      final path = folder.folderPath;
      if (path == null) continue;
      try {
        final bookmark = await _channel.invokeMethod<String>('bookmark', path);
        if (bookmark != null) bookmarks[path] = bookmark;
      } catch (_) {
        // Keep a previous bookmark when the folder is temporarily unavailable.
      }
    }
    bookmarks.removeWhere(
      (path, _) => index.folders.every((folder) => folder.folderPath != path),
    );
    return bookmarks;
  }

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
