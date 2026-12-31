import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/artwork.dart';
import 'package:poliplay/cbz_archive.dart';

void main() {
  test(
    'EPUB uses its declared cover before guessing from image names',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final epub = Archive()
        ..addFile(
          ArchiveFile.string(
            'OPS/book.opf',
            '<package><manifest><item properties="cover-image" href="art/front%20page.jpg"/></manifest></package>',
          ),
        )
        ..addFile(ArchiveFile.bytes('OPS/cover.jpg', [1, 2]))
        ..addFile(ArchiveFile.bytes('OPS/art/front page.jpg', [3, 4]));
      final file = await File('${dir.path}/book.epub')
          .writeAsBytes(ZipEncoder().encode(epub));
      expect(epubCover(file.path), [3, 4]);
    },
  );

  test('CBZ uses a named cover before the first page', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final cbz = Archive()
      ..addFile(ArchiveFile.bytes('page01.jpg', [1, 2]))
      ..addFile(ArchiveFile.bytes('cover.jpg', [3, 4]));
    final file = await File('${dir.path}/book.cbz')
        .writeAsBytes(ZipEncoder().encode(cbz));
    expect(cbzCover(file.path), [3, 4]);
  });
}
