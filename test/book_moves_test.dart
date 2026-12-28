import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:poliplay/book_moves.dart';
import 'package:poliplay/book_organizer.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/organization.dart';
import 'package:poliplay/reader_state_store.dart';

void main() {
  late Directory dir;
  late File file;
  late EpubBook book;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('books');
    file = File(p.join(dir.path, 'Fiction', 'Part 1.pdf'));
    await file.create(recursive: true);
    await file.writeAsString('original');
    book = EpubBook(
      path: file.path,
      title: 'Part 1',
      format: 'pdf',
      author: 'A. Writer',
      fields: {'series': 'Moon/Sun'},
    );
  });
  tearDown(() => dir.delete(recursive: true));

  test(
    'layouts preview only, skip missing tags and reject traversal',
    () async {
      for (final entry in {
        BookLayout.series: 'Moon_Sun',
        BookLayout.author: 'A. Writer',
        BookLayout.nested: 'A. Writer/Moon_Sun',
        BookLayout.format: 'PDF',
      }.entries) {
        final row = (await planBooks(dir.path, [book], entry.key)).single;
        expect(
          row.to,
          p.join(dir.path, p.normalize(entry.value), 'Part 1.pdf'),
        );
        expect(await File(row.to).exists(), isFalse);
      }
      expect(
        (await planBooks(dir.path, [
          EpubBook(path: file.path, title: 'untagged'),
        ], BookLayout.author)).single.skip,
        'Missing author',
      );
      await expectLater(
        planBooks(dir.path, [book], BookLayout.folder, folder: '../outside'),
        throwsFormatException,
      );
    },
  );

  test(
    'move preserves bytes, progress, Continue, shelves and quote aliases',
    () async {
      final row = (await planBooks(
        dir.path,
        [book],
        BookLayout.folder,
        folder: 'Books/Comics',
      )).single;
      final store = ReaderStateStore(directory: dir);
      await store.savePosition('pdf:${file.path}', {'page': 4}, progress: .5);
      await store.saveLastSelected({'kind': 'book', 'path': file.path});
      Organization org() => Organization(
        () async => File(p.join(dir.path, 'org.json')),
        () {},
        (e) => fail('$e'),
      );
      final data = org();
      data.data['books:${file.path}'] = {'Shelf': 'Favorites'};
      await moveBook(dir.path, row);
      final paths = {row.from: row.to};
      await store.moveBooks(paths);
      data.moveBooks(paths);
      await data.saved;
      final restored = org();
      await restored.load();
      expect(restored.quotePaths[row.from], row.to);
      expect(restored.data['books:${row.to}']?['Shelf'], 'Favorites');
      expect(await file.exists(), isFalse);
      expect(await File(row.to).readAsString(), 'original');
      final state = await store.load();
      expect(state.positions['pdf:${row.to}']['position']['page'], 4);
      expect(state.lastSelected?['path'], row.to);
      expect(
        (await planBooks(
          dir.path,
          [relocated(book, paths)],
          BookLayout.folder,
          folder: 'Books/Comics',
        )).single.skip,
        'Already in place',
      );
    },
  );

  test('never overwrites a new destination or follows a folder link', () async {
    final row = (await planBooks(dir.path, [book], BookLayout.author)).single;
    final target = File(row.to);
    await target.create(recursive: true);
    await target.writeAsString('keep');
    await expectLater(
      moveBook(dir.path, row),
      throwsA(isA<FileSystemException>()),
    );
    expect(await target.readAsString(), 'keep');
    expect(await file.readAsString(), 'original');
    if (!Platform.isWindows) {
      await Link(p.join(dir.path, 'link')).create(dir.parent.path);
      final linked = (await planBooks(
        dir.path,
        [book],
        BookLayout.folder,
        folder: 'link',
      )).single;
      await expectLater(
        moveBook(dir.path, linked),
        throwsA(isA<FileSystemException>()),
      );
    }
  });

  testWidgets('preview and cancel leave originals alone', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BookOrganizer(
            root: dir.path,
            books: [book],
            record: (_) async => fail('unexpected move'),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'Books/Comics');
    final preview = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'Preview'),
    );
    await tester.runAsync(() async {
      await (preview.onPressed! as Future<void> Function())();
    });
    await tester.pumpAndSettle();
    expect(find.text('Move 1'), findsOneWidget);
    expect(file.existsSync(), isTrue);
    await tester.tap(find.text('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Preview'), findsOneWidget);
  });
}
