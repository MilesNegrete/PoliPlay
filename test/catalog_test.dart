import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/catalog.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/organization.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test(
    'SQLite edits merge by path, reject conflicts and survive reload',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      Organization create() => Organization(
        () async => File('${dir.path}/organization.json'),
        () {},
        (e) => fail('$e'),
      );
      final org = create();
      const book = EpubBook(path: 'book.epub', title: 'Book');
      const song = LibraryMediaFile(
        path: 'song.mp3',
        name: 'Song',
        kind: MediaKind.music,
      );
      Catalog catalog() => Catalog(org, [book], [song], [], [], (_) => false);
      final path = '${dir.path}/catalog.sqlite';
      catalog().exportTo(path);
      expect(catalog().edits(path), isEmpty);
      final db = sqlite3.open(path);
      db.execute(
        "UPDATE catalog SET author='Jane', series='Stories', shelf='Travel' WHERE kind='books'",
      );
      db.execute(
        "UPDATE catalog SET artist='Band', track=2 WHERE kind='music'",
      );
      db.close();
      org.data['books:book.epub'] = {'Author': 'Later'};
      expect(() => catalog().edits(path), throwsFormatException);
      org.data.clear();
      await org.importChanges(catalog().edits(path));
      expect(catalog().edits(path), isEmpty);
      final restored = create();
      await restored.load();
      expect(restored.book(book).author, 'Jane');
      expect(restored.book(book).fields['series'], 'Stories');
      expect(restored.song(song).number, 2);
      expect(restored.song(song).artist, 'Band');
      expect(restored.choices('books', 'Shelf'), ['Travel']);
    },
  );
}
