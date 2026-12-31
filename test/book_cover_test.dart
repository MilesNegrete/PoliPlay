import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/artwork.dart';
import 'package:poliplay/book_cover.dart';
import 'package:poliplay/epub_scanner.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  late Directory root;
  late Directory covers;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('poliplay-covers-');
    covers = Directory('${root.path}/covers');
    coverDirectoryOverride = covers;
    Artwork.clearCache();
  });

  tearDown(() async {
    coverDirectoryOverride = null;
    Artwork.clearCache();
    await root.delete(recursive: true);
  });

  test('custom covers save, restore, and follow a moved book', () async {
    const path = '/library/novel.epub';
    await saveBookCover(path, _png);
    expect(await loadBookCover(path), _png);

    await moveBookCovers({path: '/library/moved.epub'});
    expect(await loadBookCover(path), isNull);
    expect(await loadBookCover('/library/moved.epub'), _png);

    await clearBookCover('/library/moved.epub');
    expect(await loadBookCover('/library/moved.epub'), isNull);
  });

  test('artwork prefers a custom cover over the file cover', () async {
    final epub = Archive()
      ..addFile(ArchiveFile.bytes('cover.jpg', [1, 2, 3]));
    final file = await File('${root.path}/book.epub')
        .writeAsBytes(ZipEncoder().encode(epub));
    await saveBookCover(file.path, _png);
    expect(await Artwork(file.path, 'epub').image, _png);
  });

  test('EPUB and CBZ cover pickers list the images in the book', () async {
    final epub = Archive()
      ..addFile(ArchiveFile.bytes('OPS/cover.png', _png))
      ..addFile(ArchiveFile.bytes('OPS/chapter.png', _png))
      ..addFile(ArchiveFile.string('OPS/chapter.xhtml', '<p>Hi</p>'));
    final epubFile = await File('${root.path}/book.epub')
        .writeAsBytes(ZipEncoder().encode(epub));
    final epubSource = await openCoverSource(epubFile.path, 'epub');
    addTearDown(epubSource.close);
    expect(
      epubSource.candidates.map((item) => item.label),
      ['chapter.png', 'cover.png'],
    );
    expect(await epubSource.candidates.first.load(), _png);

    final cbz = Archive()
      ..addFile(ArchiveFile.bytes('1.png', _png))
      ..addFile(ArchiveFile.bytes('2.png', _png));
    final cbzFile = await File('${root.path}/book.cbz')
        .writeAsBytes(ZipEncoder().encode(cbz));
    final cbzSource = await openCoverSource(cbzFile.path, 'cbz');
    addTearDown(cbzSource.close);
    expect(cbzSource.candidates.map((item) => item.label), [
      'Page 1',
      'Page 2',
    ]);
    expect(await cbzSource.candidates.last.load(), _png);
  });

  testWidgets('library cover picker can choose an image from the book', (
    tester,
  ) async {
    final epub = Archive()
      ..addFile(ArchiveFile.bytes('cover.png', _png))
      ..addFile(ArchiveFile.bytes('plate.png', _png));
    final file = File('${root.path}/book.epub');
    await tester.runAsync(
      () => file.writeAsBytes(ZipEncoder().encode(epub)),
    );
    final book = EpubBook(path: file.path, title: 'Illustrated');

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => chooseBookCover(context, book),
              child: const Text('Change Cover'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Change Cover'));
    for (var i = 0; i < 50 && find.text('plate.png').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('Illustrated'), findsOneWidget);
    expect(find.text('cover.png'), findsOneWidget);
    expect(find.text('plate.png'), findsOneWidget);
    await tester.tap(find.text('plate.png'));
    Uint8List? saved;
    for (var i = 0; i < 50 && saved == null; i++) {
      saved = await tester.runAsync<Uint8List?>(
        () => loadBookCover(file.path),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(saved, _png);
  });
}
