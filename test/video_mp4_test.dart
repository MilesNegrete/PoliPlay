import 'package:poliplay/eink.dart';

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/library_store.dart';
import 'package:poliplay/main.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/notes_library.dart';
import 'package:poliplay/reader_state_store.dart';

class _MissingFile extends Fake implements File {
  @override
  Future<bool> exists() async => false;
}

class _Library extends LibraryStore {
  @override
  Future<File> organizationFile() async => _MissingFile();

  static const snapshot = LibrarySnapshot(
    folderPath: 'media',
    books: [],
    photos: [],
    mediaFiles: [
      LibraryMediaFile(
        path: '/Movies/movie.mp4',
        name: 'movie.mp4',
        kind: MediaKind.video,
      ),
      LibraryMediaFile(
        path: '/Movies/episode.mkv',
        name: 'episode.mkv',
        kind: MediaKind.video,
      ),
    ],
  );

  @override
  Future<LibrarySnapshot> load() async => snapshot;

  @override
  Future<AndroidLibraryIndex> loadIndex() async =>
      const AndroidLibraryIndex([snapshot]);
}

class _Notes extends NotesStore {
  @override
  Future<List<NoteEntry>> load() async => [];
}

class _Reader extends ReaderStateStore {
  @override
  Future<SavedReaderState> load() async => const SavedReaderState(
    settings: {},
    positions: {},
    wordsByDay: {},
    lastSelected: null,
    statsPeriod: 'week',
  );
}

void main() {
  testWidgets('Video lists scanned mp4 files', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1280, 900);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          notesStore: _Notes(),
          libraryStore: _Library(),
          readerStateStore: _Reader(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Video').first);
    await tester.pumpAndSettle();
    expect(find.text('movie.mp4'), findsOneWidget);
    expect(find.text('episode.mkv'), findsOneWidget);
    expect(find.text('All videos'), findsOneWidget);
    display.enabled = true;
    addTearDown(() => display.enabled = false);
    await tester.tap(find.text('movie.mp4'));
    await tester.pumpAndSettle();
    expect(find.text('Play video on E Ink?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('All videos'), findsOneWidget);
  });
}
