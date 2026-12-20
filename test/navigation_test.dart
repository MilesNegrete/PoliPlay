import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/library_store.dart';
import 'package:poliplay/main.dart';
import 'package:poliplay/notes_library.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/photo_scanner.dart';
import 'package:poliplay/reader_state_store.dart';

class _MissingFile extends Fake implements File {
  @override
  Future<bool> exists() async => false;
}

class _Library extends LibraryStore {
  @override
  Future<File> organizationFile() async => _MissingFile();

  @override
  Future<LibrarySnapshot> load() async => const LibrarySnapshot(
    folderPath: 'media',
    books: [EpubBook(path: 'novel.epub', title: 'A novel')],
    photos: [LibraryPhoto(path: 'lake.jpg', name: 'Lake')],
    mediaFiles: [
      LibraryMediaFile(
        path: 'novel.m4b',
        name: 'Recording',
        kind: MediaKind.audiobook,
      ),
      LibraryMediaFile(path: 'song.mp3', name: 'Song', kind: MediaKind.music),
      LibraryMediaFile(path: 'clip.mp4', name: 'Clip', kind: MediaKind.video),
    ],
  );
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
  for (final width in [1280.0, 600.0]) {
    testWidgets('Media navigation at width $width', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, 900);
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
      final nav = width >= 760
          ? find.byType(ListView)
          : find.byType(NavigationBar);
      expect(find.text('Your home'), findsOneWidget);
      expect(find.text('My library'), findsNothing);
      expect(find.text('Library'), findsNothing);
      expect(find.text('Movies watched'), findsNothing);
      for (final section in {
        'Books': 'A novel',
        'Notes': 'Your notes',
        'Audiobooks': 'Recording',
        'Pictures': 'Lake',
        'Music': 'Song',
        'Video': 'Clip',
        'Home': 'Your home',
      }.entries) {
        await tester.tap(
          find.descendant(of: nav, matching: find.text(section.key)).first,
        );
        await tester.pumpAndSettle();
        for (final item in [
          'A novel',
          'Recording',
          'Lake',
          'Song',
          'Your home',
          'Your notes',
          'Clip',
        ]) {
          expect(
            find.text(item),
            item == section.value ? findsOneWidget : findsNothing,
          );
        }
      }
    });
  }
}
