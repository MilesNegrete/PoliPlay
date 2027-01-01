import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:poliplay/about_poliplay.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/library_store.dart';
import 'package:poliplay/main.dart';
import 'package:poliplay/artwork.dart';
import 'package:poliplay/notes_library.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/photo_scanner.dart';
import 'package:poliplay/reader_state_store.dart';

class _MissingFile extends Fake implements File {
  @override
  Future<bool> exists() async => false;
}

class _Library extends LibraryStore {
  AndroidLibraryIndex? saved;

  @override
  Future<void> saveIndex(AndroidLibraryIndex index) async {
    saved = index;
  }

  @override
  Future<File> organizationFile() async => _MissingFile();

  static const snapshot = LibrarySnapshot(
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
  Future<void> clearItemSelection(Set<String> paths) async {}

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
  testWidgets(
    'About opens the bundled privacy policy and reports the installed version',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 800);
      addTearDown(tester.view.reset);
      PackageInfo.setMockInitialValues(
        appName: 'PoliPlay',
        packageName: 'test.app',
        version: '1.2.3',
        buildNumber: '99',
        buildSignature: '',
      );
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
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('About PoliPlay'));
      await tester.pumpAndSettle();
      expect(find.text('Version 1.2.3 (build 99)'), findsOneWidget);
      expect(find.text('milesnegrete@gmail.com'), findsOneWidget);
      expect(find.text('Open-source licenses'), findsOneWidget);
      await tester.tap(find.text('Privacy policy'));
      await tester.pumpAndSettle();
      final source = await rootBundle.loadString(privacyAsset);
      expect(tester.widget<Markdown>(find.byType(Markdown)).data, source);
      expect(source, contains('mailto:milesnegrete@gmail.com'));
      expect(source, contains('Storage, security and deletion'));
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open-source licenses'));
      await tester.pumpAndSettle();
      expect(find.byType(LicensePage), findsOneWidget);
    },
  );

  testWidgets('media selection survives folding and sidebar changes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(820, 880);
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
    Future<void> tap(Finder target) async {
      await tester.tap(target.first);
      await tester.pumpAndSettle();
    }

    await tap(
      find.descendant(of: find.byType(ListView), matching: find.text('Music')),
    );
    await tap(find.byTooltip('More options'));
    await tap(find.text('Select'));
    await tap(find.text('Select all'));
    await tap(find.byTooltip('Hide sidebar'));
    expect(find.byTooltip('Show sidebar'), findsOneWidget);
    for (final width in [360.0, 820.0]) {
      tester.view.physicalSize = Size(width, 880);
      await tester.pumpAndSettle();
      expect(find.text('1 selected'), findsOneWidget);
    }
    await tap(find.byTooltip('Show sidebar'));
    expect(find.text('1 selected'), findsOneWidget);
  });
  testWidgets('compact music and video selection and section management', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 840);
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
    Future<void> tap(Finder target) async {
      await tester.tap(target.first);
      await tester.pumpAndSettle();
    }

    for (final section in ['Music', 'Video']) {
      await tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(section),
        ),
      );
      await tap(find.byTooltip('More options'));
      await tap(find.text('Select'));
      await tap(find.text('Select all'));
      expect(find.text('1 selected'), findsOneWidget);
      await tap(find.byType(CheckboxListTile));
      expect(find.text('0 selected'), findsOneWidget);
      await tap(find.byTooltip('Cancel selection'));
    }
    await tap(find.byTooltip('More options'));
    expect(find.byType(PopupMenuItem<String>), findsNWidgets(3));
    await tap(find.text('Settings'));
    expect(find.byType(SimpleDialogOption), findsNWidgets(7));
    for (final label in [
      'Library Folders',
      'Device and Appearance',
      'Wi-Fi progress sync',
      'Diagnostics',
      'Export SQLite Database',
      'Import SQLite Database',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    await tap(find.text('Library Sections'));
    await tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Video'),
      ),
    );
    await tap(find.text('Done'));
    expect(find.text('Your home'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Video'),
      ),
      findsNothing,
    );
  });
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
        final path = const {
          'Pictures': 'lake.jpg',
          'Music': 'song.mp3',
          'Video': 'clip.mp4',
        }[section.key];
        if (path != null) {
          await tester.enterText(find.byType(TextField), 'missing');
          await tester.pumpAndSettle();
          expect(find.text('No matches.'), findsOneWidget);
          await tester.enterText(find.byType(TextField), path.toUpperCase());
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Details'));
          await tester.pumpAndSettle();
          expect(find.text(path), findsOneWidget);
          await tester.tap(find.text('Close'));
          await tester.pumpAndSettle();
          await tester.tap(find.byTooltip('Clear search'));
          await tester.pumpAndSettle();
        }
        if (['Books', 'Music', 'Video'].contains(section.key)) {
          await tester.tap(find.byTooltip('Show artwork only'));
          await tester.pumpAndSettle();
          expect(find.byType(ArtworkTile), findsOneWidget);
          if (section.key == 'Books') {
            await tester.longPress(find.byType(ArtworkTile));
            await tester.pumpAndSettle();
            expect(find.text('1 selected'), findsOneWidget);
            await tester.tap(find.byTooltip('Cancel selection'));
            await tester.pumpAndSettle();
          }
          await tester.tap(find.byTooltip('Show list'));
          await tester.pumpAndSettle();
          expect(find.byType(ArtworkTile), findsNothing);
        }
      }
    });
  }

  testWidgets(
    'right click offers cover and file actions and confirms removal',
    (tester) async {
      final library = _Library();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(900, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: HomePage(
            notesStore: _Notes(),
            libraryStore: library,
            readerStateStore: _Reader(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(ListView),
          matching: find.text('Books'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.text('A novel'),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit Metadata'), findsOneWidget);
      expect(find.text('Change Cover'), findsOneWidget);
      if (Platform.isLinux) {
        expect(find.text('Show in File Manager'), findsOneWidget);
      }
      await tester.tap(find.text('Remove from Library'));
      await tester.pumpAndSettle();
      expect(library.saved, isNull);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(library.saved!.library.books, isEmpty);
      expect(library.saved!.library.mediaFiles, hasLength(3));
      expect(find.text('A novel'), findsNothing);
    },
  );
}
