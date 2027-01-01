import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/artwork.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/library_store.dart';
import 'package:poliplay/main.dart';
import 'package:poliplay/notes_library.dart';
import 'package:poliplay/organization.dart';
import 'package:poliplay/reader_state_store.dart';

void main() {
  const books = [
    EpubBook(
      path: 'one',
      title: 'Book One',
      author: 'A. Writer',
      fields: {'series': 'Stories'},
    ),
    EpubBook(
      path: 'two',
      title: 'Book Two',
      author: 'A. Writer',
      fields: {'series': 'Stories'},
    ),
    EpubBook(path: 'solo', title: 'Standalone'),
  ];

  test('next book follows manual order and stops at series boundaries', () {
    final org = Organization(() async => throw Exception(), () {}, (_) {});
    expect(nextSeriesBook(books.first, books.reversed, org), books[1]);
    expect(nextSeriesBook(books[1], books, org), isNull);
    expect(nextSeriesBook(books.last, books, org), isNull);
    org.data['books:two'] = {'order': '1'};
    expect(nextSeriesBook(books[1], books, org), books.first);
    expect(nextSeriesBook(books.first, books, org), isNull);
  });

  test('series tiles keep the furthest started book in front', () {
    final org = Organization(() async => throw Exception(), () {}, (_) {});
    org.sort = 'Series';
    final visible = [...books]..sort(org.compareBooks);
    final groups = seriesGroups(visible, org);
    expect(groups.map((group) => group.map((book) => book.title).toList()), [
      ['Book One', 'Book Two'],
      ['Standalone'],
    ]);
    expect(seriesCover(groups.first, {}).title, 'Book One');
    expect(seriesCover(groups.first, {'two': 0.2}).title, 'Book Two');
    expect(seriesCover(groups.first, {'one': 1, 'two': 0.4}).title, 'Book Two');
  });

  test(
    'pinned covers survive reload and can return to reading progress',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      Organization create() => Organization(
        () async => File('${dir.path}/organization.json'),
        () {},
        (error) => fail(error.toString()),
      );
      final org = create();
      final members = books.take(2).toList();
      const progress = {'two': 0.3};
      org.setSeriesCover('Stories', 'one');
      await org.saved;
      final restored = create();
      await restored.load();
      expect(restored.frontBook(members, progress).path, 'one');
      expect(restored.frontBook([books[1]], progress).path, 'two');
      expect(nextSeriesBook(books.first, books, restored), books[1]);
      restored.setSeriesCover('Stories', null);
      await restored.saved;
      expect(restored.frontBook(members, progress).path, 'two');
    },
  );

  test(
    'started progress survives a reader-state reload and book move',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final store = ReaderStateStore(directory: dir);
      await store.markStarted('one');
      await store.savePosition(
        'epub',
        {'chapter': 1},
        progress: 0.4,
        path: 'two',
      );
      await store.moveBooks({'two': 'deux'});
      final saved = await store.load();
      expect(saved.started['one'], 0.0001);
      expect(saved.started['deux'], 0.4);
      expect(saved.started.containsKey('two'), isFalse);
    },
  );

  testWidgets('series metadata edits apply to every book in the series', (
    tester,
  ) async {
    final org = Organization(() async => throw Exception(), () {}, (_) {});
    org.assign(books.take(2).toList(), {'one', 'two'}, 'Stories');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => org.editSeries(context, books, 'Stories'),
              child: const Text('Edit'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Edit'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Series Metadata'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Stories'), 'Tales');
    await tester.enterText(
      find.widgetWithText(TextField, 'A. Writer'),
      'B. Writer',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final updated = books.map(org.book).toList();
    expect(
      updated.take(2).every((book) => book.fields['series'] == 'Tales'),
      isTrue,
    );
    expect(updated.take(2).every((book) => book.author == 'B. Writer'), isTrue);
    expect(updated.last.fields['series'], isNull);
  });

  testWidgets('series context menu offers metadata, view series, and select', (
    tester,
  ) async {
    var viewed = false;
    var selected = false;
    var edited = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaMenu(
            actions: [
              ('Edit Series Metadata', () => edited = true),
              ('View Series', () => viewed = true),
              ('Select', () => selected = true),
            ],
            edit: () {},
            child: const Text('Stories'),
          ),
        ),
      ),
    );
    await tester.longPress(find.text('Stories'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Series Metadata'), findsOneWidget);
    expect(find.text('View Series'), findsOneWidget);
    expect(find.text('Select'), findsOneWidget);
    await tester.tap(find.text('View Series'));
    await tester.pumpAndSettle();
    expect(viewed, isTrue);

    await tester.tap(
      find.text('Stories'),
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit Series Metadata'));
    await tester.pumpAndSettle();
    expect(edited, isTrue);

    await tester.longPress(find.text('Stories'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select'));
    await tester.pumpAndSettle();
    expect(selected, isTrue);
  });

  testWidgets('series view shows one stacked tile on the furthest read book', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          notesStore: _Notes(),
          libraryStore: _SeriesLibrary(),
          readerStateStore: _Reader(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(ListView), matching: find.text('Books')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Sort books'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sort by Series'));
    await tester.pumpAndSettle();
    expect(find.text('Stories'), findsOneWidget);
    expect(find.text('Book Two · #2 of 2'), findsOneWidget);
    expect(find.text('Book One'), findsNothing);
    expect(find.text('Standalone'), findsOneWidget);

    await tester.longPress(find.text('Stories'));
    await tester.pumpAndSettle();
    expect(find.text('Edit Series Metadata'), findsOneWidget);
    expect(find.text('View Series'), findsOneWidget);
    expect(find.text('Select'), findsOneWidget);
    await tester.tap(find.text('View Series'));
    await tester.pumpAndSettle();
    expect(find.text('Book One'), findsOneWidget);
    expect(find.text('Book Two'), findsOneWidget);
    expect(find.text('Standalone'), findsNothing);
    expect(find.text('Continue'), findsOneWidget);
    expect(find.text('Read'), findsOneWidget);
    await tester.tap(find.byTooltip('Set as top cover').first);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Use automatic cover'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Book One · #1 of 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Show artwork only'));
    await tester.pumpAndSettle();
    expect(find.byType(StackedArtworkTile), findsOneWidget);
    await tester.longPress(find.byType(StackedArtworkTile));
    await tester.pumpAndSettle();
    expect(find.text('Edit Series Metadata'), findsOneWidget);
    expect(find.text('View Series'), findsOneWidget);
    expect(find.text('Select'), findsOneWidget);
  });

  testWidgets('series position dropdown moves a book to the chosen place', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(900, 800);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: HomePage(
          notesStore: _Notes(),
          libraryStore: _SeriesLibrary(),
          readerStateStore: _Reader(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(of: find.byType(ListView), matching: find.text('Books')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Stories · #1'), findsOneWidget);
    expect(find.text('Stories · #2'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('two-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('#1').last);
    await tester.pumpAndSettle();
    expect(find.text('Stories · #1'), findsOneWidget);
    expect(find.text('Stories · #2'), findsOneWidget);
    expect(find.byKey(const ValueKey('two-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('one-1')), findsOneWidget);
  });
}

class _MissingFile extends Fake implements File {
  @override
  Future<bool> exists() async => false;
}

class _Notes extends NotesStore {
  @override
  Future<List<NoteEntry>> load() async => [];
}

class _SeriesLibrary extends LibraryStore {
  @override
  Future<File> organizationFile() async => _MissingFile();

  @override
  Future<AndroidLibraryIndex> loadIndex() async => const AndroidLibraryIndex([
    LibrarySnapshot(
      folderPath: 'media',
      books: [
        EpubBook(
          path: 'one',
          title: 'Book One',
          author: 'A. Writer',
          fields: {'series': 'Stories'},
        ),
        EpubBook(
          path: 'two',
          title: 'Book Two',
          author: 'A. Writer',
          fields: {'series': 'Stories'},
        ),
        EpubBook(path: 'solo', title: 'Standalone'),
      ],
      photos: [],
      mediaFiles: [],
    ),
  ]);
}

class _Reader extends ReaderStateStore {
  @override
  Future<SavedReaderState> load() async => const SavedReaderState(
    settings: {},
    positions: {},
    wordsByDay: {},
    lastSelected: null,
    statsPeriod: 'week',
    started: {'two': 0.3},
  );
}
