import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/catalog.dart';
import 'package:poliplay/audiobooks.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/media_serial.dart';
import 'package:poliplay/organization.dart';
import 'package:poliplay/photo_scanner.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('prefixes, overrides and leading zeroes', () {
    expect(
      mediaSerial(bookPrefix('ISBN 978-0-306-40615-7'), '000000000001'),
      'B978030640615700000001',
    );
    expect(bookPrefix('uuid'), 'B');
    LibraryMediaFile video(String name) =>
        LibraryMediaFile(path: name, name: name, kind: MediaKind.video);
    expect(mediaPrefix(video('Film.mp4'), null), 'M');
    expect(mediaPrefix(video('Show.S01E01.mp4'), null), 'S');
    expect(mediaPrefix(video('YouTube/clip.mp4'), null), 'W');
    expect(mediaPrefix(video('clip.mp4'), {'Series': 'Show'}), 'S');
    expect(mediaPrefix(video('clip.mp4'), {'Video type': 'Web video'}), 'W');
    const audio = LibraryMediaFile(
      path: 'Podcasts/a.mp3',
      name: 'a.mp3',
      kind: MediaKind.music,
    );
    expect(mediaPrefix(audio, null), 'P');
    expect(mediaPrefix(audio, {'Podcast': 'false'}), 'C');
  });
  test('catalog tracks copied photos and skips ambiguous matches', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final org = Organization(
      () async => File('${dir.path}/org'),
      () {},
      (e) => fail('$e'),
    );
    Future<Catalog> catalog(List<String> names) async {
      final c = Catalog(
        org,
        [],
        [],
        [
          for (final name in names)
            LibraryPhoto(name: 'photo', path: '${dir.path}/$name'),
        ],
        [],
        (_) => false,
      );
      await c.prepareSerials();
      return c;
    }

    final file = await File('${dir.path}/a.jpg')
        .writeAsBytes(List.filled(60000, 42));
    final path = '${dir.path}/export.sqlite';
    (await catalog(['a.jpg'])).exportTo(path);
    final db = sqlite3.open(path);
    expect(
      db.select('SELECT Serial FROM catalog').single['Serial'],
      matches(r'^O\d{8}$'),
    );
    db.execute("UPDATE catalog SET Shelf='Travel'");
    db.close();
    await file.copy('${dir.path}/b.jpg');
    await file.copy('${dir.path}/c.jpg');
    expect(
      (await catalog(['b.jpg'])).edits(path).values.single['Shelf'],
      'Travel',
    );
    expect((await catalog(['b.jpg', 'c.jpg'])).edits(path), isEmpty);
  });
  test(
    'multi-file recording exports one linked edition and distinct serials',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final org = Organization(
        () async => File('${dir.path}/org'),
        () {},
        (e) => fail('$e'),
      );
      final shelf = AudioShelf();
      final book = EpubBook(path: '${dir.path}/rain.epub', title: 'Rain');
      await File(book.path).writeAsString('ebook');
      final files = [
        for (final name in ['1.mp3', '2.mp3'])
          LibraryMediaFile(
            path: '${dir.path}/$name',
            name: name,
            kind: MediaKind.audiobook,
          ),
      ];
      for (final f in files) {
        await File(f.path).writeAsString(f.name);
      }
      final audio = shelf.books(files).single;
      shelf.links.link(audio.id, book.path);
      shelf.links.details[audio.id] = {'identifier': '9780306406157'};
      final catalog = Catalog(
        org,
        [book],
        files,
        [],
        [],
        shelf.contains,
        shelf: shelf,
      );
      await catalog.prepareSerials();
      final path = '${dir.path}/library.sqlite';
      catalog.exportTo(path);
      final db = sqlite3.open(path);
      addTearDown(db.close);
      final serial = db
          .select("SELECT Serial FROM catalog WHERE kind='books'")
          .single['Serial'];
      final tracks = db.select(
        "SELECT Serial,LinkedBookSerial FROM catalog WHERE kind='audiobooks'",
      );
      expect(tracks.map((row) => row['Serial']).toSet(), hasLength(2));
      for (final track in tracks) {
        expect(track['Serial'], startsWith('B9780306406157'));
        expect(track['LinkedBookSerial'], serial);
      }
    },
  );
}
