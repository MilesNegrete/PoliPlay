import 'package:material_ui/material_ui.dart';
import 'package:poliplay/match_dialog.dart';

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/book_match.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/audiobooks.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/library_store.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync());
  tearDown(() => dir.deleteSync(recursive: true));
  test('scan PDF and MOBI metadata and restore index', () async {
    File('${dir.path}/a.pdf').writeAsStringSync(
      r'%PDF /Title (Rain) /Author (Jane) /Lang (en) /ISBN (123)',
    );
    final bytes = Uint8List(400);
    final data = ByteData.sublistView(bytes);
    data.setUint32(78, 100);
    bytes.setAll(116, ascii.encode('MOBI'));
    data.setUint32(120, 128);
    bytes.setAll(244, ascii.encode('EXTH'));
    data.setUint32(248, 24);
    data.setUint32(252, 1);
    data.setUint32(256, 503);
    data.setUint32(260, 12);
    bytes.setAll(264, ascii.encode('Snow'));
    File('${dir.path}/b.MOBI').writeAsBytesSync(bytes);
    final books = await EpubScanner().scan(dir.path);
    final snapshot = LibrarySnapshot(
      folderPath: dir.path,
      books: books,
      photos: [],
      mediaFiles: [],
    );
    final restored = LibrarySnapshot.fromJson(
      jsonDecode(jsonEncode(snapshot.toJson())),
    ).books;
    expect(restored.first.fields['identifier'], '123');
    expect(restored.first.author, 'Jane');
    expect(restored.last.title, 'Snow');
    expect(restored.last.format, 'mobi');
  });
  test(
    'identifier outweighs title, warnings and rejection are pair-specific',
    () {
      const books = [
        EpubBook(path: 'a', title: 'Rain'),
        EpubBook(
          path: 'b',
          title: 'Pluie',
          fields: {
            'language': 'fr',
            'identifier': 'urn:isbn:12-3',
            'edition': 'Abridged',
          },
        ),
      ];
      final links = BookLinks();
      const audio = {'title': 'Rain', 'identifier': '123', 'language': 'en'};
      final best = links.rank('r', books, audio).first;
      expect(best.book.path, 'b');
      expect(best.warnings, hasLength(2));
      links.rejected['r'] = {'b'};
      expect(links.rank('r', books, audio).single.book.path, 'a');
      expect(links.rank('r', books, audio, manual: true), hasLength(2));
      expect(links.rank('other', books, audio), hasLength(2));
    },
  );
  test('link and unlink preserve resume through restart', () async {
    final file = File('${dir.path}/state');
    final shelf = AudioShelf();
    await shelf.restore(file);
    final book = AudioBook('r', 'Rain', [
      const LibraryMediaFile(
        path: 'r',
        name: 'Rain',
        kind: MediaKind.audiobook,
      ),
    ]);
    shelf.remember(book, 0, 456);
    shelf.links.link('r', 'a');
    shelf.links.rejected['r'] = {'b'};
    shelf.save();
    await shelf.saved;
    final restored = AudioShelf();
    await restored.restore(file);
    expect(restored.links.linked.remove('r'), 'a');
    expect(restored.links.rejected['r'], {'b'});
    expect(restored.resume(book).offset, 456);
  });

  testWidgets('matching needs confirmation and can be undone', (tester) async {
    final shelf = AudioShelf();
    final book = AudioBook('r', 'Rain.m4b', [
      const LibraryMediaFile(
        path: 'r',
        name: 'Rain.m4b',
        kind: MediaKind.audiobook,
      ),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => MatchDialog(shelf, book, const [
                  EpubBook(path: 'a', title: 'Rain'),
                ]),
              ),
              child: const Text('Review'),
            ),
          ),
        ),
      ),
    );
    Future<void> tap(String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Review');
    await tap('Rain');
    await tap('Cancel');
    expect(shelf.links.linked, isEmpty);
    await tap('Rain');
    await tap('Link');
    expect(shelf.links.linked['r'], 'a');
    await tap('Review');
    await tap('Unlink');
    expect(shelf.links.linked, isEmpty);
    await tap('Later');
  });
  testWidgets('link from ebook and choose linked audio for playback', (
    tester,
  ) async {
    final shelf = AudioShelf();
    final audio = AudioBook('id', 'Rain', [
      const LibraryMediaFile(
        path: 'rain.m4b',
        name: 'rain.m4b',
        kind: MediaKind.audiobook,
      ),
    ]);
    AudioBook? selected;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                selected = await chooseAudiobook(
                  context,
                  shelf,
                  const EpubBook(path: 'rain.epub', title: 'Rain'),
                  [audio],
                );
              },
              child: const Text('Choose'),
            ),
          ),
        ),
      ),
    );
    for (final label in ['Choose', 'Rain', 'Link']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }
    expect(shelf.links.linked['id'], 'rain.epub');
    await tester.tap(find.byTooltip('Listen'));
    await tester.pumpAndSettle();
    expect(selected, audio);
  });
}
