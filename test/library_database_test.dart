import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/continuity_store.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/library_database.dart';
import 'package:poliplay/library_store.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/reader_state_store.dart';

void main() {
  late Directory root;
  late LibraryDatabase db;
  late File index, reader;
  late LibraryStore library;
  late ReaderStateStore state;
  setUp(() {
    root = Directory.systemTemp.createTempSync('poliplay_');
    final old = Directory('${root.path}/old')..createSync();
    db = LibraryDatabase(root, legacyDirectory: old);
    library = LibraryStore(database: db);
    state = ReaderStateStore(database: db);
    index = File('${old.path}/library.json')
      ..writeAsStringSync(
        jsonEncode({
          'version': 1,
          'folderPath': '/books',
          'books': [
            {'path': 'a.epub', 'title': 'A', 'author': 'B', 'wordCount': 500},
          ],
          'photos': [
            {'path': 'b.jpg', 'name': 'B'},
          ],
          'mediaFiles': [
            for (final kind in ['video', 'music'])
              {'path': kind, 'name': kind, 'kind': kind},
          ],
        }),
      );
    reader = File('${root.path}/reader_state.json')
      ..writeAsStringSync(
        jsonEncode({
          'version': 1,
          'settings': {'fontSize': 20},
          'positions': {
            'hash': {
              'position': {'offset': 8},
              'progress': 0.3,
            },
            'old': {'offset': 5},
          },
          'wordsByDay': {'2020-01-01': 40},
          'statsPeriod': 'year',
          'lastSelected': {'path': 'a.epub'},
        }),
      );
  });
  tearDown(() => root.deleteSync(recursive: true));

  test(
    'imports both v1 stores once and serializes concurrent reader saves',
    () async {
      final snapshot = (await library.load())!;
      expect(snapshot.folderPath, '/books');
      expect(snapshot.books.single.wordCount, 500);
      expect(snapshot.photos.single.path, 'b.jpg');
      expect(snapshot.mediaFiles.map((m) => m.kind), [
        MediaKind.video,
        MediaKind.music,
      ]);
      final initial = await state.load();
      expect(initial.positions['old']['offset'], 5);
      expect(initial.settings['fontSize'], 20);
      expect(initial.statsPeriod, 'year');
      expect(initial.lastSelected!['path'], 'a.epub');
      expect((await state.openEdition('a.epub', 'hash'))!['progress'], .3);
      await Future.wait([
        state.saveSettings({'fontSize': 24}),
        ReaderStateStore(database: db).saveStatsPeriod('month'),
        state.recordWordsRead(10),
        state.savePosition('hash', {'offset': 12}, progress: .5),
      ]);
      final saved = await ReaderStateStore(database: LibraryDatabase(root))
          .load();
      expect(saved.settings['fontSize'], 24);
      expect(saved.statsPeriod, 'month');
      expect(saved.positions['hash']['position']['offset'], 12);
      expect(saved.wordsByDay.values.reduce((a, b) => a + b), 50);
      expect(jsonDecode(reader.readAsStringSync())['settings']['fontSize'], 20);
      expect(index.existsSync(), isTrue);
    },
  );

  test('late book metadata never replaces a newer scan', () async {
    await library.load();
    const updated = EpubBook(path: 'a.epub', title: 'A', wordCount: 700);
    await library.updateBook(updated);
    expect((await library.load())!.books.single.wordCount, 700);
    await library.save(
      const LibrarySnapshot(
        folderPath: 'other',
        books: [],
        photos: [],
        mediaFiles: [],
      ),
    );
    await library.updateBook(updated);
    expect((await library.load())!.books, isEmpty);
  });

  test('broken import rolls back and retries', () async {
    final original = reader.readAsStringSync();
    reader.writeAsStringSync('broken');
    await expectLater(library.load(), throwsFormatException);
    reader.writeAsStringSync(original);
    expect((await library.load())!.books.single.title, 'A');
    expect((await state.load()).positions.length, 2);
  });

  test('scanner separates M4B without reclassifying music', () async {
    for (final name in ['b.M4B', 'c.mp3']) {
      File('${root.path}/$name').createSync();
    }
    final media = await MediaScanner().scan(root.path);
    expect(media.map((m) => m.kind), [MediaKind.audiobook, MediaKind.music]);
  });

  test('IDs, anchors, offsets and notes survive linking and rescans', () async {
    final store = ContinuityStore(db);
    final snapshot = (await library.load())!;
    snapshot.mediaFiles.add(
      const LibraryMediaFile(
        path: 'a.m4b',
        name: 'Audio',
        kind: MediaKind.audiobook,
      ),
    );
    await library.save(snapshot);
    final book = (await store.identify('a.epub'))!;
    final audio = (await store.identify('a.m4b'))!;
    await state.openEdition('a.epub', 'hash');
    await store.saveOffset(audio.variant, const Duration(seconds: 30));
    await store.annotate(audio.variant, AnnotationKind.clip, {
      'from': 20,
      'to': 30,
    });
    await store.link(book.variant, audio.variant);
    await store.saveAlignment(book.variant, audio.variant, 'hash', 'v1', {
      'start': 10,
    });
    await library.save(
      const LibrarySnapshot(
        folderPath: 'other',
        books: [],
        photos: [],
        mediaFiles: [],
      ),
    );
    expect((await library.load())!.mediaFiles, isEmpty);
    await library.save(snapshot);
    expect(await store.identify('a.epub'), book);
    expect((await store.identify('a.m4b'))!.work, book.work);
    expect(await store.alignment(book.variant, audio.variant, 'hash', 'v1'), {
      'start': 10,
    });
    expect(
      await store.alignment(book.variant, audio.variant, 'hash', 'v2'),
      isNull,
    );
    await store.unlink(audio.variant);
    expect(await store.identify('a.m4b'), audio);
    expect((await store.history(audio.variant)).single['offsetMs'], 30000);
    expect((await store.history(book.variant)).single['progress'], .3);
    expect((await store.annotations(audio.variant)).single['kind'], 'clip');
    expect(
      await store.alignment(book.variant, audio.variant, 'hash', 'v1'),
      isNull,
    );
  });
}
