import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/cbz_archive.dart';
import 'package:poliplay/epub_scanner.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

List<int> comicBytes({Map<String, List<int>> pages = const {}, String? info}) {
  final archive = Archive();
  if (info != null) {
    archive.addFile(ArchiveFile.string('ComicInfo.xml', info));
  }
  for (final entry in pages.entries) {
    archive.addFile(ArchiveFile.bytes(entry.key, entry.value));
  }
  return ZipEncoder().encode(archive);
}

void main() {
  test('CBZ pages use natural order and skip sidecar files', () {
    expect(naturalCompare('page2.jpg', 'page10.jpg'), lessThan(0));
    expect(
      comicPages(
        ZipDecoder().decodeBytes(
          comicBytes(
            pages: {
              'page10.png': _png,
              'page2.png': _png,
              '__MACOSX/page1.png': _png,
              'notes.txt': utf8.encode('skip'),
            },
          ),
        ),
      ),
      ['page2.png', 'page10.png'],
    );
  });

  test('ComicInfo supplies title, writer, series and reading direction', () {
    expect(
      comicInfoFields('''
<ComicInfo>
  <Series>River</Series>
  <Number>3</Number>
  <Writer>Ada</Writer>
  <Manga>YesAndRightToLeft</Manga>
  <LanguageISO>ja</LanguageISO>
</ComicInfo>
'''),
      {
        'series': 'River',
        'seriesIndex': '3',
        'author': 'Ada',
        'manga': 'rtl',
        'language': 'ja',
        'title': 'River #3',
      },
    );
  });

  test('scanner reads CBZ metadata and falls back to the filename', () async {
    expect(EpubScanner.formatOf('Hero.cbz'), 'cbz');
    expect(
      EpubScanner.formatOf('Hero', 'application/vnd.comicbook+zip'),
      'cbz',
    );
    final root = await Directory.systemTemp.createTemp('poliplay-cbz-');
    addTearDown(() => root.delete(recursive: true));
    final named = File('${root.path}/Named.cbz')
      ..writeAsBytesSync(
        comicBytes(
          pages: {'001.png': _png, 'cover.png': _png},
          info: '<ComicInfo><Title>Named comic</Title><Writer>Bea</Writer></ComicInfo>',
        ),
      );
    final plain = File('${root.path}/Plain.cbz')
      ..writeAsBytesSync(comicBytes(pages: {'1.png': _png}));
    final namedBook = await EpubScanner().readBook(named.path);
    expect(namedBook.format, 'cbz');
    expect(namedBook.title, 'Named comic');
    expect(namedBook.author, 'Bea');
    expect(cbzCover(named.path), _png);
    final plainBook = await EpubScanner().readBook(plain.path);
    expect(plainBook.title, 'Plain');
    final archive = CbzArchive.open(plain.path);
    addTearDown(archive.close);
    expect(archive.pages, ['1.png']);
    expect(archive.pageBytes(0), _png);
  });
}
