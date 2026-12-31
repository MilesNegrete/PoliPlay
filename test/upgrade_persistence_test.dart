import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/audiobooks.dart';
import 'package:poliplay/book_notes.dart';
import 'package:poliplay/library_store.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/music_queue.dart';
import 'package:poliplay/notes_library.dart';
import 'package:poliplay/organization.dart';
import 'package:poliplay/reader_state_store.dart';
import 'package:poliplay/video_history.dart';

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('poliplay-upgrade-');
  });
  tearDown(() => root.delete(recursive: true));

  test(
    'simultaneous Home, PDF and EPUB saves retain independent fields',
    () async {
      ReaderStateStore reader() => ReaderStateStore(directory: root);
      await Future.wait([
        reader().saveSettings({'fontSize': 22}),
        reader().savePosition('pdf', {'page': 7}, progress: 0.4),
        reader().savePosition('epub', {'chapter': 3}, progress: 0.2),
        reader().saveLastSelected({'kind': 'book', 'path': 'novel.epub'}),
        reader().saveStatsPeriod('year'),
        for (var i = 0; i < 12; i++) reader().recordWordsRead(5),
      ]);
      final saved = await reader().load();
      expect(saved.settings['fontSize'], 22);
      expect(saved.positions['pdf']['position']['page'], 7);
      expect(saved.positions['epub']['progress'], 0.2);
      expect(saved.lastSelected?['path'], 'novel.epub');
      expect(saved.statsPeriod, 'year');
      expect(saved.wordsByDay.values.cast<int>().reduce((a, b) => a + b), 60);
    },
  );

  test(
    'unreadable and future reader state are not silently replaced',
    () async {
      final file = File('${root.path}/reader_state.json');
      for (final contents in [
        '{"version":1,',
        '{"version":42,"notes":"retain"}',
      ]) {
        await file.writeAsString(contents);
        await expectLater(
          ReaderStateStore(directory: root).saveStatsPeriod('year'),
          throwsFormatException,
        );
        expect(await file.readAsString(), contents);
      }
    },
  );

  test('legacy library upgrade preserves playlists, shelves, bookmarks and Markdown', () async {
    final store = LibraryStore(directory: root);
    final folder = Directory('${root.path}/poliplay')..createSync();
    const tree = 'content://provider/tree/primary%3AMedia';
    const path = '$tree/document/primary%3AMedia%2F';
    final index = File('${folder.path}/library.json');
    await index.writeAsString(
      jsonEncode({
        'version': 1,
        'folderPath': tree,
        'books': [
          {'path': '${path}story.epub', 'title': 'Story'},
        ],
        'mediaFiles': [
          for (final file in ['one.mp3', 'two.mp3', 'talk.m4b', 'film.mp4'])
            {
              'path': '$path$file',
              'name': file,
              'kind': MediaScanner.kindFor(file)!.name,
            },
        ],
      }),
    );
    final legacy = await store.loadAndroid();
    final media = legacy.library.mediaFiles;
    final songs = media.take(2).toList();
    final queue = MusicQueue()..setLibrary(songs);
    await queue.restore(await store.musicFile());
    queue.addTracks('Mix', songs.reversed.toList());
    queue.select(songs.last);
    queue.speed = 1.5;
    final audio = AudioShelf();
    await audio.restore(await store.audiobookFile());
    audio.remember(audio.books(media).single, 0, 20200);
    final video = VideoHistory();
    await video.load(await store.videoFile());
    await video.save(media.last.path, const Duration(seconds: 26));
    final org = Organization(store.organizationFile, () {}, (e) => fail('$e'));
    org.hiddenSections.add('pictures');
    org.data['music:${songs.first.path}'] = {
      'Shelf': 'Road',
      'Podcast': 'true',
    };
    org.save();
    final notebook = BookNotes(root, 'edition', 'Story');
    await notebook.save(BookNote({'page': 8}, 'Selected text'), 'My comment');
    final note = await createNote(root, 'Private draft');
    await note.saveMarkdown('# Private draft\n\n**Saved**');
    await Future.wait([
      queue.saved,
      audio.saved,
      org.saved,
      store.saveAndroid(legacy),
    ]);
    expect(jsonDecode(await index.readAsString())['version'], 2);

    final updated = LibraryStore(directory: root);
    final library = (await updated.loadAndroid()).library;
    expect(library.folderPath, tree);
    expect(library.books.single.title, 'Story');
    final restored = MusicQueue()..setLibrary(library.mediaFiles);
    await restored.restore(await updated.musicFile());
    expect(
      restored.playlist('Mix').map((s) => s.path),
      songs.reversed.map((s) => s.path),
    );
    expect(restored.current?.path, songs.last.path);
    expect(restored.restorePaused, isTrue);
    expect(restored.speed, 1.5);
    final shelf = AudioShelf();
    await shelf.restore(await updated.audiobookFile());
    expect(shelf.resume(shelf.books(library.mediaFiles).single).offset, 20200);
    final history = VideoHistory();
    await history.load(await updated.videoFile());
    expect(history.resume(media.last.path), const Duration(seconds: 26));
    final grouping = Organization(
      updated.organizationFile,
      () {},
      (e) => fail('$e'),
    );
    await grouping.load();
    expect(grouping.hiddenSections, contains('pictures'));
    expect(grouping.data, org.data);
    final reopened = BookNotes(root, 'edition', 'Story');
    await reopened.reload();
    expect(reopened.notes.single.comment, 'My comment');
    expect(reopened.notes.single.anchor, {'page': 8});
    expect(reopened.notes.single.quote, 'Selected text');
    final draft = (await listNotes(root)).singleWhere((n) => n.standalone).book;
    await draft.reload();
    expect(draft.markdown, note.markdown);
  });
}
