import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/library_scanner.dart';
import 'package:poliplay/library_store.dart';
import 'package:poliplay/media_scanner.dart';

void main() {
  test('one folder walk finds books, photos and media', () async {
    final root = await Directory.systemTemp.createTemp('poliplay-scan-');
    addTearDown(() => root.delete(recursive: true));
    final epub = Archive()
      ..addFile(
        ArchiveFile.string(
          'META-INF/container.xml',
          '<container><rootfiles><rootfile full-path="book.opf"/></rootfiles></container>',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'book.opf',
          '<package xmlns:dc="http://purl.org/dc/elements/1.1/"><metadata><dc:title>River</dc:title><dc:creator>Ada</dc:creator></metadata></package>',
        ),
      )
      ..addFile(ArchiveFile.string('chapter.xhtml', '<p>Hello world</p>'));
    File('${root.path}/River.epub').writeAsBytesSync(ZipEncoder().encode(epub));
    File('${root.path}/Lake.jpg').writeAsBytesSync(const [1, 2, 3]);
    File('${root.path}/Hero.cbz').writeAsBytesSync(
      ZipEncoder().encode(
        Archive()..addFile(ArchiveFile.bytes('1.png', const [1, 2, 3])),
      ),
    );
    File('${root.path}/Song.mp3').writeAsBytesSync(const [4, 5, 6]);
    File('${root.path}/Clip.mp4').writeAsBytesSync(const [7, 8, 9]);

    final snapshot = await LibraryScanner().scanFolder(root.path);
    expect(snapshot.books.map((book) => book.title), ['Hero', 'River']);
    expect(snapshot.books.last.author, 'Ada');
    expect(snapshot.books.last.wordCount, 0);
    expect(snapshot.books.first.format, 'cbz');
    expect(snapshot.photos.single.name, 'Lake.jpg');
    expect(snapshot.mediaFiles.map((file) => file.kind), [
      MediaKind.video,
      MediaKind.music,
    ]);
  });

  test('rescan reuses metadata when the file is unchanged', () async {
    final root = await Directory.systemTemp.createTemp('poliplay-rescan-');
    addTearDown(() => root.delete(recursive: true));
    File('${root.path}/Notes.pdf').writeAsStringSync('%PDF /Title (Keep)');
    final first = await LibraryScanner().scanFolder(root.path);
    expect(first.books.single.title, 'Keep');
    final reused = first.books.single.copyWith(title: 'Cached title');
    final second = await LibraryScanner().scanFolder(
      root.path,
      previous: first.copyWithBooks([reused]),
    );
    expect(second.books.single.title, 'Cached title');
  });

  test('scan loads the library in batches of five files', () async {
    final root = await Directory.systemTemp.createTemp('poliplay-batch-');
    addTearDown(() => root.delete(recursive: true));
    for (var i = 1; i <= 12; i++) {
      File('${root.path}/Photo${i.toString().padLeft(2, '0')}.jpg')
          .writeAsBytesSync([i]);
    }

    final batches = <int>[];
    final snapshot = await LibraryScanner().scanFolder(
      root.path,
      onBatch: (partial) => batches.add(
        partial.books.length +
            partial.photos.length +
            partial.mediaFiles.length,
      ),
    );
    expect(snapshot.photos, hasLength(12));
    expect(batches, [5, 10, 12]);
  });

  test('EPUB metadata can be read without counting words', () async {
    final root = await Directory.systemTemp.createTemp('poliplay-epub-');
    addTearDown(() => root.delete(recursive: true));
    final epub = Archive()
      ..addFile(
        ArchiveFile.string(
          'META-INF/container.xml',
          '<container><rootfiles><rootfile full-path="book.opf"/></rootfiles></container>',
        ),
      )
      ..addFile(
        ArchiveFile.string(
          'book.opf',
          '<package xmlns:dc="http://purl.org/dc/elements/1.1/"><metadata><dc:title>Fast</dc:title></metadata></package>',
        ),
      )
      ..addFile(ArchiveFile.string('chapter.xhtml', '<p>One two three</p>'));
    final file = File('${root.path}/Fast.epub')
      ..writeAsBytesSync(ZipEncoder().encode(epub));
    final book = await EpubScanner().readBook(file.path);
    expect(book.title, 'Fast');
    expect(book.wordCount, 0);
    expect(await EpubScanner().countWords(file.path), 3);
  });
}

extension on LibrarySnapshot {
  LibrarySnapshot copyWithBooks(List<EpubBook> books) => LibrarySnapshot(
    folderPath: folderPath,
    books: books,
    photos: photos,
    mediaFiles: mediaFiles,
  );
}
