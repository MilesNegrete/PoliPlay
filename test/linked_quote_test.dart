import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:galley/galley.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/book_notes.dart';
import 'package:poliplay/linked_quote.dart';
import 'package:poliplay/mobi_reader.dart';

import 'mobi_reader_test.dart' show fixture;

void main() {
  test(
    'linked highlight keeps anchors and comments through edits and removal',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final book = BookNotes(dir, 'edition', 'Title');
      final note = BookNote({
        'start': const DocumentPosition(2, 1, 0).toJson(),
        'end': const DocumentPosition(2, 1, 5).toJson(),
      }, 'Words');
      final link = LinkedQuote.fromNote(book, 'a.epub', 'Chapter 3', note);
      await book.save(note, 'First', linkedPassage: link.markdown);
      await book.reload();
      expect(book.notes.single.quote, 'Words');
      await book.save(note, 'Second');
      expect(book.notes.single.comment, 'Second');
      expect(LinkedQuote.parse(book.markdown).single.href, link.href);
      await book.save(note, null);
      expect(LinkedQuote.parse(book.markdown), isEmpty);
    },
  );

  test('PDF quote retains multi-page offsets without serializing geometry', () {
    final note = BookNote({
      'pages': [
        {
          'page': 2,
          'start': 10,
          'end': 20,
          'boxes': [
            [1, 2, 3, 4],
          ],
        },
        {'page': 3, 'start': 0, 'end': 7},
      ],
    }, 'First line\r\nSecond line');
    final quote = LinkedQuote.fromNote(
      BookNotes(Directory.current, 'edition', 'Book'),
      '/private/book.pdf',
      'Page 2',
      note,
    );
    expect(
      quote.markdown,
      startsWith('> First line\n> Second line\n>\n> [Page 2]'),
    );
    expect(quote.markdown, isNot(contains('/private')));
    final parsed = LinkedQuote.parse(quote.markdown.replaceAll('\n', '\r\n'))
        .single;
    expect(parsed.ranges, [
      [2, 10, 20],
      [3, 0, 7],
    ]);
    expect(parsed.matches(note.quote), isTrue);
    expect(parsed.matches('different'), isFalse);
  });

  test('Cornell notes and linked quotes survive rebuilding the Markdown index', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final book = BookNotes(dir, 'edition', 'Title');
    final note = BookNote({
      'start': const DocumentPosition(1, 2, 3).toJson(),
      'end': const DocumentPosition(1, 4, 5).toJson(),
    }, 'Résumé\n\nPart two');
    await book.save(note, 'Comment');
    final quote = LinkedQuote.fromNote(book, 'book.epub', 'Chapter 2', note);
    await book.saveMarkdown(
      '${book.markdown}\n${NoteTemplate.cornell.markdown}\n${quote.markdown}\n',
    );
    await File('${dir.path}/notes.sqlite').delete();
    final reopened = BookNotes(dir, 'edition', 'Title');
    await reopened.reload();
    expect(reopened.notes.single.comment, 'Comment');
    final link = LinkedQuote.parse(reopened.markdown).single;
    expect(link.ranges, [
      [1, 2, 3, 4, 5],
    ]);
    expect(link.text, note.quote);
    expect(link.edition, book.edition);
    expect(link.source, LinkedQuote.sourceKey('book.epub'));
    expect(reopened.markdown, contains('### Summary'));
  });

  testWidgets(
    'reopened text anchors still select the same passage after reflow',
    (tester) async {
      final bytes = mobiToEpub(
        fixture(
          utf8.encode(
            '<p>Intro</p><mbp:pagebreak/><p>Exact passage and more</p>',
          ),
        ),
      );
      Future<GalleyController> open(double size) async {
        final book = (await tester.runAsync(() => EpubBook.fromBytes(bytes)))!;
        final controller = GalleyController()
          ..preferences = ReaderPreferences(
            fontSize: Preference(size, policy: PreferencePolicy.force),
          );
        await tester.pumpWidget(
          MaterialApp(home: GalleyReader(controller: controller)),
        );
        final opening = controller.open(book);
        for (var i = 0; i < 100 && !controller.value.layoutComplete; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 20));
        }
        await opening;
        addTearDown(() async {
          controller.dispose();
          await book.close();
        });
        return controller;
      }

      final first = await open(16);
      final start = (await tester.runAsync(
        () => first.positionAfter(const DocumentPosition(1, 0, 0), 0),
      ))!;
      final end = (await tester.runAsync(
        () => first.positionAfter(start, 13),
      ))!;
      final note = BookNote({
        'start': start.toJson(),
        'end': end.toJson(),
      }, 'Exact passage');
      final markdown = LinkedQuote.fromNote(
        BookNotes(Directory.current, 'edition', 'Book'),
        'novel.mobi',
        'Chapter 2',
        note,
      ).markdown;
      await tester.pumpWidget(const SizedBox());
      tester.view.physicalSize = const Size(960, 1200);
      addTearDown(tester.view.reset);
      final second = await open(24);
      final link = LinkedQuote.parse(markdown).single;
      final r = link.ranges.single;
      final a = DocumentPosition(r[0], r[1], r[2]),
          b = DocumentPosition(r[0], r[3], r[4]);
      final passage = await tester.runAsync(() => second.textBetween(a, b));
      expect(passage, link.text);
      final jump = second.goTo(a);
      await tester.pumpAndSettle();
      await jump;
      second.select(a, b);
      await tester.pumpAndSettle();
      expect(second.selection.value?.text, link.text);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
