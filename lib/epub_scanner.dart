import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'android_library.dart';
import 'book_metadata.dart';
import 'cbz_archive.dart';
import 'media_scanner.dart';
import 'work_pool.dart';
import 'zip_range.dart';

import 'package:archive/archive_io.dart';
import 'package:xml/xml.dart';

class EpubBook {
  const EpubBook({
    required this.path,
    required this.title,
    this.author,
    this.format = "epub",
    this.fields = const {},
    this.wordCount = 0,
    this.size = 0,
    this.modified = 0,
  });

  final String path;
  final String title;
  final String? author;
  final int wordCount;
  final String format;
  final Map<String, String> fields;
  final int size;
  final int modified;

  bool sameFile(int size, int modified) =>
      size > 0 &&
      modified > 0 &&
      this.size == size &&
      this.modified == modified;

  EpubBook copyWith({
    String? path,
    String? title,
    String? author,
    String? format,
    Map<String, String>? fields,
    int? wordCount,
    int? size,
    int? modified,
  }) => EpubBook(
    path: path ?? this.path,
    title: title ?? this.title,
    author: author ?? this.author,
    format: format ?? this.format,
    fields: fields ?? this.fields,
    wordCount: wordCount ?? this.wordCount,
    size: size ?? this.size,
    modified: modified ?? this.modified,
  );
}

class EpubScanner {
  static String? formatOf(String name, [String? mime]) {
    if (isEpub(name, mime)) return 'epub';
    final type = mime?.split(';').first.trim().toLowerCase();
    final lower = name.trim().toLowerCase();
    if (lower.endsWith('.pdf') || type == 'application/pdf') return 'pdf';
    if (lower.endsWith('.mobi') || type == 'application/x-mobipocket-ebook') {
      return 'mobi';
    }
    if (lower.endsWith('.cbz') ||
        type == 'application/vnd.comicbook+zip' ||
        type == 'application/x-cbz' ||
        type == 'application/x-comicbook+zip') {
      return 'cbz';
    }
    return null;
  }

  static bool isEpub(String name, [String? mimeType]) =>
      name.trim().toLowerCase().endsWith('.epub') ||
      mimeType?.split(';').first.trim().toLowerCase() == 'application/epub+zip';

  static String titleFromName(String name) {
    final trimmed = name.trim();
    if (trimmed.toLowerCase().endsWith('.epub') && trimmed.length > 5) {
      return trimmed.substring(0, trimmed.length - 5);
    }
    return trimmed.isEmpty ? 'Untitled EPUB' : trimmed;
  }

  Future<EpubBook> readBook(
    String path, {
    String? source,
    String? title,
    String? format,
    int size = 0,
    int modified = 0,
    bool countWords = false,
  }) async {
    final kind = format ?? formatOf(path) ?? 'epub';
    if (kind == 'epub') {
      return _readBook(
        path,
        source: source,
        title: title,
        size: size,
        modified: modified,
        countWords: countWords,
      );
    }
    if (kind == 'cbz') {
      return _readCbz(
        path,
        source: source,
        title: title,
        size: size,
        modified: modified,
      );
    }
    final fallback =
        title ??
        path
            .split(Platform.pathSeparator)
            .last
            .replaceFirst(RegExp(r'\.[^.]+$'), '');
    Map<String, String> fields = {};
    try {
      fields = await _readOtherFields(path, kind);
    } catch (_) {
      /* Keep filename for unreadable metadata. */
    }
    return EpubBook(
      path: source ?? path,
      title: fields['title'] ?? fallback,
      author: fields['author'],
      format: kind,
      fields: fields,
      size: size,
      modified: modified,
    );
  }

  Future<int> countWords(String path) async {
    try {
      if (AndroidLibrary.isContentUri(path)) {
        final local = await AndroidLibrary.localFile(path);
        return _countWordsFromFile(local);
      }
      return _countWordsFromFile(path);
    } catch (_) {
      return 0;
    }
  }

  Future<List<EpubBook>> scan(
    String folderPath, {
    Map<String, EpubBook> previous = const {},
  }) async {
    final folder = Directory(folderPath);
    if (!await folder.exists()) {
      throw FileSystemException(
        'The selected folder is not available.',
        folderPath,
      );
    }

    final files = <({String path, int size, int modified})>[];
    await for (final entity in folder.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is File &&
          !isIgnoredLibrarySidecar(entity.path) &&
          formatOf(entity.path) != null) {
        final stat = await entity.stat();
        files.add((
          path: entity.path,
          size: stat.size,
          modified: stat.modified.millisecondsSinceEpoch,
        ));
      }
    }

    files.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return mapLimit(files, 4, (file) async {
      final cached = previous[file.path];
      if (cached != null && cached.sameFile(file.size, file.modified)) {
        return cached;
      }
      return readBook(file.path, size: file.size, modified: file.modified);
    });
  }

  Future<EpubBook> _readBook(
    String path, {
    String? source,
    String? title,
    int size = 0,
    int modified = 0,
    bool countWords = false,
  }) async {
    final bookPath = source ?? path;
    final fallbackTitle = title ?? _fileTitle(path);
    try {
      final parts = await _epubParts(path, countWords: countWords);
      if (parts == null) {
        return EpubBook(
          path: bookPath,
          title: fallbackTitle,
          size: size,
          modified: modified,
        );
      }
      const dcNamespace = 'http://purl.org/dc/elements/1.1/';
      final metadataTitle =
          _metadataValue(parts.package, 'title', dcNamespace) ?? fallbackTitle;
      final author = _metadataValue(parts.package, 'creator', dcNamespace);
      return EpubBook(
        path: bookPath,
        title: metadataTitle,
        author: author,
        fields: packageFields(parts.package),
        wordCount: parts.wordCount,
        size: size,
        modified: modified,
      );
    } catch (_) {
      // Keep a discovered EPUB in the library even if its metadata is damaged.
      return EpubBook(
        path: bookPath,
        title: fallbackTitle,
        size: size,
        modified: modified,
      );
    }
  }

  Future<({XmlDocument package, int wordCount})?> _epubParts(
    String path, {
    required bool countWords,
  }) async {
    if (AndroidLibrary.isContentUri(path)) {
      try {
        final size = await AndroidLibrary.fileSize(path);
        final files = await zipReadFiles(
          (offset, length) => AndroidLibrary.readRange(path, offset, length),
          size,
          (name) =>
              name == 'META-INF/container.xml' ||
              name.toLowerCase().endsWith('.opf') ||
              (countWords && _isChapter(name)),
        );
        final parts = _partsFromZipMap(files, countWords: countWords);
        if (parts != null) return parts;
      } catch (_) {}
      final local = await AndroidLibrary.localFile(path, temporary: true);
      try {
        return await _epubParts(local, countWords: countWords);
      } finally {
        try {
          await File(local).delete();
        } on FileSystemException {
          // Android can evict temporary files from the app cache.
        }
      }
    }

    final input = InputFileStream(path);
    try {
      final archive = ZipDecoder().decodeStream(input);
      final containerEntry = archive.findFile('META-INF/container.xml');
      if (containerEntry == null) return null;
      final container = XmlDocument.parse(utf8.decode(containerEntry.content));
      final rootfiles = container.findAllElements('rootfile');
      if (rootfiles.isEmpty) return null;
      final packagePath = rootfiles.first.getAttribute('full-path');
      final packageEntry = packagePath == null
          ? null
          : archive.findFile(packagePath);
      if (packageEntry == null) return null;
      return (
        package: XmlDocument.parse(utf8.decode(packageEntry.content)),
        wordCount: countWords ? _countWords(archive) : 0,
      );
    } finally {
      input.closeSync();
    }
  }

  ({XmlDocument package, int wordCount})? _partsFromZipMap(
    Map<String, Uint8List> files, {
    required bool countWords,
  }) {
    final containerBytes = files['META-INF/container.xml'];
    if (containerBytes == null) return null;
    final container = XmlDocument.parse(utf8.decode(containerBytes));
    final rootfiles = container.findAllElements('rootfile');
    if (rootfiles.isEmpty) return null;
    final packagePath = rootfiles.first.getAttribute('full-path');
    final packageBytes = packagePath == null ? null : files[packagePath];
    if (packageBytes == null) return null;
    var words = 0;
    if (countWords) {
      for (final entry in files.entries) {
        if (_isChapter(entry.key)) words += _countChapter(entry.value);
      }
    }
    return (
      package: XmlDocument.parse(utf8.decode(packageBytes)),
      wordCount: words,
    );
  }

  Future<EpubBook> _readCbz(
    String path, {
    String? source,
    String? title,
    int size = 0,
    int modified = 0,
  }) async {
    final bookPath = source ?? path;
    final fallback =
        title ??
        path
            .split(Platform.pathSeparator)
            .last
            .replaceFirst(RegExp(r'\.[^.]+$'), '');
    Map<String, String> fields = {};
    try {
      fields = await _readCbzFields(path);
    } catch (_) {
      /* Keep filename for unreadable metadata. */
    }
    return EpubBook(
      path: bookPath,
      title: fields['title'] ?? fallback,
      author: fields['author'],
      format: 'cbz',
      fields: fields,
      size: size,
      modified: modified,
    );
  }

  Future<Map<String, String>> _readCbzFields(String path) async {
    if (!AndroidLibrary.isContentUri(path)) return cbzFields(path);
    try {
      final size = await AndroidLibrary.fileSize(path);
      final files = await zipReadFiles(
        (offset, length) => AndroidLibrary.readRange(path, offset, length),
        size,
        isComicInfoName,
      );
      for (final entry in files.entries) {
        if (!isComicInfoName(entry.key)) continue;
        return comicInfoFields(utf8.decode(entry.value, allowMalformed: true));
      }
    } catch (_) {}
    final local = await AndroidLibrary.localFile(path, temporary: true);
    try {
      return cbzFields(local);
    } finally {
      try {
        await File(local).delete();
      } on FileSystemException {
        // Android can evict temporary files from the app cache.
      }
    }
  }

  Future<Map<String, String>> _readOtherFields(String path, String kind) async {
    if (!AndroidLibrary.isContentUri(path)) {
      return readFields(File(path), kind);
    }
    const limit = 1024 * 1024;
    final size = await AndroidLibrary.fileSize(path);
    final head = await AndroidLibrary.readRange(
      path,
      0,
      size < limit ? size : limit,
    );
    if (kind == 'mobi' || size <= limit) {
      return fieldsFromBytes(kind, head);
    }
    final tailOffset = size > 2 * limit ? size - limit : limit;
    final tail = await AndroidLibrary.readRange(
      path,
      tailOffset,
      size - tailOffset,
    );
    return fieldsFromBytes(kind, head, tail);
  }

  String? _metadataValue(XmlDocument document, String name, String namespace) {
    for (final element in document.findAllElements(
      name,
      namespace: namespace,
    )) {
      final value = element.innerText.trim();
      if (value.isNotEmpty) return value;
    }
    return null;
  }

  int _countWordsFromFile(String path) {
    final input = InputFileStream(path);
    try {
      return _countWords(ZipDecoder().decodeStream(input));
    } finally {
      input.closeSync();
    }
  }

  int _countWords(Archive archive) {
    var count = 0;
    for (final entry in archive.files) {
      if (!entry.isFile || !_isChapter(entry.name)) continue;
      try {
        count += _countChapter(entry.content);
      } catch (_) {
        // A damaged chapter should not prevent the book from being listed.
      }
    }
    return count;
  }

  int _countChapter(List<int> bytes) {
    final wordBreak = RegExp(r'\s+');
    final markup = RegExp(r'<[^>]*>');
    final scripts = RegExp(
      r'<(script|style)\b[^>]*>[\s\S]*?</\1>',
      caseSensitive: false,
    );
    final contents = utf8.decode(bytes, allowMalformed: true);
    final text = contents
        .replaceAll(scripts, ' ')
        .replaceAll(markup, ' ')
        .trim();
    return text.isEmpty ? 0 : text.split(wordBreak).length;
  }

  bool _isChapter(String name) {
    final lower = name.toLowerCase();
    return lower.endsWith('.xhtml') ||
        lower.endsWith('.html') ||
        lower.endsWith('.htm');
  }

  String _fileTitle(String path) {
    final filename = path.split(Platform.pathSeparator).last;
    if (filename.toLowerCase().endsWith('.epub') && filename.length > 5) {
      return filename.substring(0, filename.length - 5);
    }
    return filename;
  }
}
