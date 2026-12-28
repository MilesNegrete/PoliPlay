import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import 'epub_scanner.dart';

enum BookLayout {
  folder('Choose a folder'),
  series('Series'),
  author('Author'),
  nested('Author / Series'),
  format('Format');

  const BookLayout(this.label);
  final String label;
}

typedef BookMove = ({String from, String to, String? skip});

String _component(String? text) => (text ?? '')
    .replaceAll(RegExp(r'[\x00-\x1f<>:"/\\|?*]'), '_')
    .trim()
    .replaceFirst(RegExp(r'[. ]+$'), '');

Future<List<BookMove>> planBooks(
  String root,
  List<EpubBook> books,
  BookLayout layout, {
  String folder = '',
}) async {
  final manual = folder.trim().split('/');
  if (layout == BookLayout.folder &&
      folder.trim().isNotEmpty &&
      manual.any((s) => s.isEmpty || s != _component(s))) {
    throw const FormatException(
      'Enter a folder inside the library, such as Books/Comics.',
    );
  }
  final used = <String>{};
  final rows = <BookMove>[];
  for (final book in books) {
    final author = _component(book.author);
    final series = _component(book.fields['series']);
    final parts = switch (layout) {
      BookLayout.folder => folder.trim().isEmpty ? <String>[] : manual,
      BookLayout.author => [author],
      BookLayout.series => [series],
      BookLayout.nested => [author, series],
      BookLayout.format => [_component(book.format.toUpperCase())],
    };
    final from = book.path;
    final to = p.joinAll([root, ...parts, p.basename(from)]);
    String? skip;
    if (parts.contains('')) {
      skip = layout == BookLayout.series || author.isNotEmpty
          ? 'Missing series'
          : 'Missing author';
    } else if (!p.isWithin(root, from) || !await File(from).exists()) {
      skip = 'Source unavailable · rescan the library';
    } else if (p.equals(from, to)) {
      skip = 'Already in place';
    } else if (await FileSystemEntity.type(to, followLinks: false) !=
            FileSystemEntityType.notFound ||
        !used.add(to.toLowerCase())) {
      skip = 'Name already in use';
    }
    rows.add((from: from, to: to, skip: skip));
  }
  return rows;
}

// File.rename can overwrite files created after the preview.
bool _renameExclusive(String from, String to) => using((arena) {
  if (Platform.isWindows) {
    final move = DynamicLibrary.open('kernel32.dll')
        .lookupFunction<
          Int32 Function(Pointer<Utf16>, Pointer<Utf16>),
          int Function(Pointer<Utf16>, Pointer<Utf16>)
        >('MoveFileW');
    return move(
          from.toNativeUtf16(allocator: arena),
          to.toNativeUtf16(allocator: arena),
        ) !=
        0;
  }
  final a = from.toNativeUtf8(allocator: arena),
      b = to.toNativeUtf8(allocator: arena);
  final lib = DynamicLibrary.process();
  if (Platform.isMacOS) {
    final move = lib
        .lookupFunction<
          Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Uint32),
          int Function(Pointer<Utf8>, Pointer<Utf8>, int)
        >('renamex_np');
    return move(a, b, 4) == 0; // RENAME_EXCL
  }
  final move = lib
      .lookupFunction<
        Int32 Function(Int32, Pointer<Utf8>, Int32, Pointer<Utf8>, Uint32),
        int Function(int, Pointer<Utf8>, int, Pointer<Utf8>, int)
      >('renameat2');
  return move(-100, a, -100, b, 1) == 0; // AT_FDCWD, RENAME_NOREPLACE
});

Future<void> moveBook(String root, BookMove row) async {
  if (row.skip != null ||
      !p.isWithin(root, row.from) ||
      !p.isWithin(root, row.to) ||
      p.basename(row.from) != p.basename(row.to) ||
      await FileSystemEntity.type(row.from, followLinks: false) !=
          FileSystemEntityType.file) {
    throw const FileSystemException('Original file unavailable');
  }
  final base = await Directory(root).resolveSymbolicLinks();
  final source = await File(row.from).resolveSymbolicLinks();
  if (!p.isWithin(base, source)) {
    throw const FileSystemException('Source outside library');
  }
  var dir = base;
  for (final part in p.split(p.relative(p.dirname(row.to), from: root))) {
    if (part == '.') continue;
    dir = p.join(dir, part);
    final type = await FileSystemEntity.type(dir, followLinks: false);
    if (type == FileSystemEntityType.notFound) {
      await Directory(dir).create();
    } else if (type != FileSystemEntityType.directory) {
      throw const FileSystemException('Folder blocked by a file or link');
    }
    if (!p.isWithin(base, await Directory(dir).resolveSymbolicLinks())) {
      throw const FileSystemException('Destination outside library');
    }
  }
  if (!_renameExclusive(source, p.join(dir, p.basename(row.to)))) {
    throw const FileSystemException(
      'Check write access, duplicate names and drive availability',
    );
  }
}

EpubBook relocated(EpubBook b, Map<String, String> paths) =>
    paths.containsKey(b.path) ? b.copyWith(path: paths[b.path]!) : b;
