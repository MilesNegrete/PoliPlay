import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/organization.dart';
import 'package:poliplay/photo_scanner.dart';

void main() {
  const books = [
    EpubBook(path: 'a', title: 'Alpha'),
    EpubBook(path: 'b', title: 'Beta'),
  ];
  test(
    'series, order and section-specific shelves survive a fresh scan',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      Organization create() => Organization(
        () async => File('${dir.path}/org.json'),
        () {},
        (e) => fail('$e'),
      );
      final org = create();
      org.assign(books, {'a', 'b'}, 'Stories');
      org.data['books:a']!['Shelf'] = 'Favorites';
      org.move(books, 1, 0);
      org.setupDismissed = true;
      org.hiddenSections.add('pictures');
      org.toggleArtwork('books');
      org.updateBook(org.book(books.first), books, {
        'Author': 'A. Smith',
        'Publisher': 'North Press',
        'ISBN': '9780306406157',
      });
      await org.saved;
      final restored = create();
      await restored.load();
      final sorted = books.map(restored.book).toList()..sort(restored.compare);
      expect(sorted.map((b) => b.title), ['Beta', 'Alpha']);
      expect(sorted.every((b) => b.fields['series'] == 'Stories'), isTrue);
      expect(sorted.last.author, 'A. Smith');
      expect(sorted.last.fields['publisher'], 'North Press');
      expect(sorted.last.fields['identifier'], '9780306406157');
      expect(restored.bySeries, isTrue);
      expect(restored.setupDismissed, isTrue);
      expect(restored.hiddenSections, {'pictures'});
      expect(restored.artworkViews, {'books'});
      restored.filters['books'] = 'Favorites';
      expect(restored.visible('books', 'a'), isTrue);
      expect(restored.visible('books', 'b'), isFalse);
      expect(restored.visible('music', 'b'), isTrue);
    },
  );
  testWidgets('bulk selection appends books in selection order', (
    tester,
  ) async {
    final org = Organization(() async => throw Exception(), () {}, (_) {});
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => org.batch(context, books, {'b', 'a'}, 'Series'),
              child: const Text('Add'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Stories');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    final sorted = books.map(org.book).toList()..sort(org.compare);
    expect(sorted.map((b) => b.title), ['Beta', 'Alpha']);
    expect(sorted.every((b) => b.fields['series'] == 'Stories'), isTrue);
  });
  testWidgets(
    'long press and secondary click open the editor without opening media',
    (tester) async {
      final org = Organization(() async => throw Exception(), () {}, (_) {});
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => MediaMenu(
                edit: () => org.edit(context, 'books', 'a', {
                  'Title': 'Alpha',
                  'Series': '',
                }, books: books),
                child: InkWell(
                  onTap: () => fail('opened book'),
                  child: const Text('Alpha'),
                ),
              ),
            ),
          ),
        ),
      );
      for (final mouse in [false, true]) {
        if (mouse) {
          await tester.tap(
            find.text('Alpha'),
            kind: PointerDeviceKind.mouse,
            buttons: kSecondaryMouseButton,
          );
        } else {
          await tester.longPress(find.text('Alpha'));
        }
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit Metadata'));
        await tester.pumpAndSettle();
        expect(find.text('Shelf'), findsOneWidget);
        expect(find.text('Series'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'right click can offer Change Cover while long press still selects',
    (tester) async {
      var selected = false;
      var changed = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MediaMenu(
              select: () => selected = true,
              edit: () {},
              menu: [
                ('Edit Metadata', () {}),
                ('Change Cover', () => changed = true),
              ],
              child: const Text('Alpha'),
            ),
          ),
        ),
      );
      await tester.longPress(find.text('Alpha'));
      await tester.pumpAndSettle();
      expect(selected, isTrue);
      expect(find.text('Change Cover'), findsNothing);

      await tester.tap(
        find.text('Alpha'),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit Metadata'), findsOneWidget);
      await tester.tap(find.text('Change Cover'));
      await tester.pumpAndSettle();
      expect(changed, isTrue);
    },
  );

  testWidgets(
    'bulk metadata edit updates music artist and album while preserving mixed fields',
    (tester) async {
      final org = Organization(() async => throw Exception(), () {}, (_) {});
      const songs = [
        LibraryMediaFile(
          path: '1.mp3',
          name: '1.mp3',
          kind: MediaKind.music,
          artist: 'Coast',
        ),
        LibraryMediaFile(
          path: '2.mp3',
          name: '2.mp3',
          kind: MediaKind.music,
          artist: 'River',
        ),
        LibraryMediaFile(
          path: '3.mp3',
          name: '3.mp3',
          kind: MediaKind.music,
          artist: 'Bay',
          album: 'Harbor',
        ),
      ];
      bool? saved;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  saved = await org.editBatch(
                    context,
                    'music',
                    {'1.mp3', '2.mp3'},
                    media: songs,
                  );
                },
                child: const Text('Bulk'),
              ),
            ),
          ),
        ),
      );

      // Cancel returns false and leaves data untouched.
      await tester.tap(find.text('Bulk'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Metadata (2 items)'), findsOneWidget);
      expect(find.text('Only changed fields will be updated.'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(saved, isFalse);
      expect(org.data, isEmpty);

      // Pick existing album from dropdown and leave mixed Artist blank.
      await tester.tap(find.text('Bulk'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Choose Album'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Harbor'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(saved, isTrue);
      final updated = songs.map(org.song).toList();
      expect(updated[0].artist, 'Coast');
      expect(updated[1].artist, 'River');
      expect(updated[0].album, 'Harbor');
      expect(updated[1].album, 'Harbor');

      // Set shared Artist and clear shared Album across both songs.
      await tester.tap(find.text('Bulk'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Artist'),
        'Various',
      );
      await tester.enterText(find.widgetWithText(TextField, 'Album'), '');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final cleared = songs.map(org.song).toList();
      expect(cleared[0].artist, 'Various');
      expect(cleared[1].artist, 'Various');
      expect(cleared[0].album, isNull);
      expect(cleared[1].album, isNull);
    },
  );

  testWidgets(
    'bulk metadata edit sets video series and season, validates season, and keeps mixed values',
    (tester) async {
      final org = Organization(() async => throw Exception(), () {}, (_) {});
      org.data['video:a.mp4'] = {'Season': '1', 'Video type': 'Movie'};
      org.data['video:b.mp4'] = {'Season': '2', 'Video type': 'Series'};
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    org.editBatch(context, 'video', {'a.mp4', 'b.mp4'}),
                child: const Text('Bulk'),
              ),
            ),
          ),
        ),
      );

      // Update Series while leaving mixed Season and mixed Video type untouched.
      await tester.tap(find.text('Bulk'));
      await tester.pumpAndSettle();
      expect(find.text('Edit Metadata (2 items)'), findsOneWidget);
      expect(find.text('Multiple values'), findsWidgets);
      await tester.enterText(find.widgetWithText(TextField, 'Season'), '-1');
      await tester.pump();
      expect(
        find.text('Enter a whole number of 0 or more'),
        findsOneWidget,
      );
      expect(
        tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
        isNull,
      );
      await tester.enterText(find.widgetWithText(TextField, 'Season'), '');
      await tester.enterText(find.widgetWithText(TextField, 'Series'), 'Show');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(org.videoSort, 'Series');
      expect(org.data['video:a.mp4'], {
        'Season': '1',
        'Video type': 'Movie',
        'Series': 'Show',
      });
      expect(org.data['video:b.mp4'], {
        'Season': '2',
        'Video type': 'Series',
        'Series': 'Show',
      });

      // Now set Season across both videos.
      await tester.tap(find.text('Bulk'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Season'), '3');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(org.data['video:a.mp4']!['Season'], '3');
      expect(org.data['video:b.mp4']!['Season'], '3');
    },
  );

  testWidgets(
    'bulk metadata edit updates author and series order across selected books',
    (tester) async {
      final org = Organization(() async => throw Exception(), () {}, (_) {});
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    org.editBatch(context, 'books', {'b', 'a'}, books: books),
                child: const Text('Bulk'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Bulk'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Author'),
        'J. Author',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Series'),
        'Chronicles',
      );
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      final sorted = books.map(org.book).toList()..sort(org.compare);
      expect(sorted.map((b) => b.title), ['Beta', 'Alpha']);
      expect(sorted.every((b) => b.author == 'J. Author'), isTrue);
      expect(sorted.every((b) => b.fields['series'] == 'Chronicles'), isTrue);
    },
  );

  test(
    'recency sorts order books, music, pictures, videos and persist across reload',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      Organization create() => Organization(
        () async => File('${dir.path}/org.json'),
        () {},
        (e) => fail('$e'),
      );
      final org = create()
        ..sort = 'Last read'
        ..musicSort = 'Last listened to'
        ..audiobookSort = 'Last listened to'
        ..pictureSort = 'Last viewed'
        ..videoSort = 'Last watched';

      const threeBooks = [
        EpubBook(path: 'a.epub', title: 'Alpha'),
        EpubBook(path: 'b.epub', title: 'Beta'),
        EpubBook(path: 'c.epub', title: 'Gamma'),
      ];
      org.recordOpened('books', 'c.epub');
      org.recordOpened('books', 'b.epub');
      final sortedBooks = [...threeBooks]..sort(org.compareBooks);
      expect(sortedBooks.map((b) => b.title), ['Beta', 'Gamma', 'Alpha']);

      // Moving a book preserves its Last read timestamp.
      org.moveBooks({'b.epub': 'moved-b.epub'});
      final movedBooks = [
        const EpubBook(path: 'a.epub', title: 'Alpha'),
        const EpubBook(path: 'moved-b.epub', title: 'Beta'),
        const EpubBook(path: 'c.epub', title: 'Gamma'),
      ]..sort(org.compareBooks);
      expect(movedBooks.map((b) => b.title), ['Beta', 'Gamma', 'Alpha']);

      const tracks = [
        LibraryMediaFile(
          path: 's1.mp3',
          name: 'A Song',
          kind: MediaKind.music,
          artist: 'Zed',
          album: 'First',
        ),
        LibraryMediaFile(
          path: 's2.mp3',
          name: 'B Song',
          kind: MediaKind.music,
          artist: 'Amy',
          album: 'Second',
        ),
        LibraryMediaFile(
          path: 's3.mp3',
          name: 'C Song',
          kind: MediaKind.music,
          artist: 'Ben',
          album: 'Third',
        ),
      ];
      org.recordOpened('music', 's3.mp3');
      final sortedMusic = [...tracks]..sort(org.compareMusic);
      expect(sortedMusic.map((t) => t.path), ['s3.mp3', 's1.mp3', 's2.mp3']);

      const pics = [
        LibraryPhoto(path: 'p1.jpg', name: 'Alpine'),
        LibraryPhoto(path: 'p2.jpg', name: 'Beach'),
        LibraryPhoto(path: 'p3.jpg', name: 'Canyon'),
      ];
      org.recordOpened('pictures', 'p2.jpg');
      org.recordOpened('pictures', 'p3.jpg');
      final sortedPics = [...pics]..sort(org.comparePictures);
      expect(sortedPics.map((p) => p.path), ['p3.jpg', 'p2.jpg', 'p1.jpg']);

      const clips = [
        LibraryMediaFile(path: 'v1.mp4', name: 'First', kind: MediaKind.video),
        LibraryMediaFile(path: 'v2.mp4', name: 'Second', kind: MediaKind.video),
        LibraryMediaFile(path: 'v3.mp4', name: 'Third', kind: MediaKind.video),
      ];
      // Legacy VideoHistory fallback orders v2 before v1; explicit lastOpened puts v3 first.
      org.recordOpened('video', 'v3.mp4');
      final sortedVideos = org
          .videoGroups(clips, recent: const ['v2.mp4', 'v1.mp4'])
          .values
          .single;
      expect(sortedVideos.map((v) => v.path), ['v3.mp4', 'v2.mp4', 'v1.mp4']);

      await org.saved;
      final restored = create();
      await restored.load();
      expect(restored.sort, 'Last read');
      expect(restored.musicSort, 'Last listened to');
      expect(restored.audiobookSort, 'Last listened to');
      expect(restored.pictureSort, 'Last viewed');
      expect(restored.videoSort, 'Last watched');
      expect(restored.openedAt('books', 'moved-b.epub'), greaterThan(0));
      expect(restored.openedAt('music', 's3.mp3'), greaterThan(0));
      expect(restored.openedAt('pictures', 'p3.jpg'), greaterThan(0));
      expect(restored.openedAt('video', 'v3.mp4'), greaterThan(0));
    },
  );
}
