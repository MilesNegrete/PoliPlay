import 'dart:io';

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/organization.dart';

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
}
