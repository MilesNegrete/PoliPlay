import 'dart:convert';
import 'dart:io';

import 'book_metadata.dart';
import 'media_scanner.dart';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

class EpubBook {
  const EpubBook({
    required this.path,
    required this.title,
    this.author,
    this.format = "epub",
    this.fields = const {},
    this.wordCount = 0,
  });

  final String path;
  final String title;
  final String? author;
  final int wordCount;
  final String format;
  final Map<String, String> fields;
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
  }) async {
    final kind = format ?? formatOf(path) ?? 'epub';
    if (kind == 'epub') {
      return _readBook(File(path), source: source, title: title);
    }
    final fallback =
        title ??
        path
            .split(Platform.pathSeparator)
            .last
            .replaceFirst(RegExp(r'\.[^.]+$'), '');
    Map<String, String> fields = {};
    try {
      fields = await readFields(File(path), kind);
    } catch (_) {
      /* Keep filename for unreadable metadata. */
    }
    return EpubBook(
      path: source ?? path,
      title: fields['title'] ?? fallback,
      author: fields['author'],
      format: kind,
      fields: fields,
    );
  }

  Future<List<EpubBook>> scan(String folderPath) async {
    final folder = Directory(folderPath);
    if (!await folder.exists()) {
      throw FileSystemException(
        'The selected folder is not available.',
        folderPath,
      );
    }

    final epubFiles = <File>[];
    await for (final entity in folder.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is File &&
          !isIgnoredLibrarySidecar(entity.path) &&
          formatOf(entity.path) != null) {
        epubFiles.add(entity);
      }
    }

    epubFiles.sort(
      (a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()),
    );
    final books = <EpubBook>[];
    for (final file in epubFiles) {
      books.add(await readBook(file.path));
    }
    return books;
  }

  Future<EpubBook> _readBook(File file, {String? source, String? title}) async {
    final path = source ?? file.path;
    final fallbackTitle = title ?? _fileTitle(file.path);
    try {
      final contents = await file.readAsBytes();
      final archive = ZipDecoder().decodeBytes(contents);
      final containerEntry = archive.findFile('META-INF/container.xml');
      if (containerEntry == null) {
        return EpubBook(path: path, title: fallbackTitle);
      }

      final container = XmlDocument.parse(utf8.decode(containerEntry.content));
      final rootfiles = container.findAllElements('rootfile');
      if (rootfiles.isEmpty) {
        return EpubBook(path: path, title: fallbackTitle);
      }

      final packagePath = rootfiles.first.getAttribute('full-path');
      final packageEntry = packagePath == null
          ? null
          : archive.findFile(packagePath);
      if (packageEntry == null) {
        return EpubBook(path: path, title: fallbackTitle);
      }

      final package = XmlDocument.parse(utf8.decode(packageEntry.content));
      const dcNamespace = 'http://purl.org/dc/elements/1.1/';
      final metadataTitle =
          _metadataValue(package, 'title', dcNamespace) ?? fallbackTitle;
      final author = _metadataValue(package, 'creator', dcNamespace);
      return EpubBook(
        path: path,
        title: metadataTitle,
        author: author,
        fields: packageFields(package),
        wordCount: _countWords(archive),
      );
    } catch (_) {
      // Keep a discovered EPUB in the library even if its metadata is damaged.
      return EpubBook(path: path, title: fallbackTitle);
    }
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

  int _countWords(Archive archive) {
    var count = 0;
    final wordBreak = RegExp(r'\s+');
    final markup = RegExp(r'<[^>]*>');
    final scripts = RegExp(
      r'<(script|style)\b[^>]*>[\s\S]*?</\1>',
      caseSensitive: false,
    );
    for (final entry in archive.files) {
      final name = entry.name.toLowerCase();
      if (!entry.isFile ||
          !(name.endsWith('.xhtml') ||
              name.endsWith('.html') ||
              name.endsWith('.htm'))) {
        continue;
      }
      try {
        final contents = utf8.decode(entry.content, allowMalformed: true);
        final text = contents
            .replaceAll(scripts, ' ')
            .replaceAll(markup, ' ')
            .trim();
        if (text.isNotEmpty) count += text.split(wordBreak).length;
      } catch (_) {
        // A damaged chapter should not prevent the book from being listed.
      }
    }
    return count;
  }

  String _fileTitle(String path) {
    final filename = path.split(Platform.pathSeparator).last;
    return filename.substring(0, filename.length - '.epub'.length);
  }
}
