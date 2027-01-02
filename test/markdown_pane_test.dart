import 'dart:io';
import 'dart:ui' show DisplayFeature, DisplayFeatureType, DisplayFeatureState;

import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/book_notes.dart';
import 'package:poliplay/device.dart';
import 'package:poliplay/eink.dart';
import 'package:poliplay/linked_quote.dart';
import 'package:poliplay/markdown_pane.dart';
import 'package:poliplay/media_link.dart';
import 'package:poliplay/notes_library.dart';
import 'package:poliplay/reader_controls.dart';

class _MemoryNotes extends BookNotes {
  _MemoryNotes() : super(Directory.current, 'test', 'Title');
  @override
  String markdown = '# Title';
  int writes = 0;
  bool conflict = false;
  @override
  Future<void> reload() async {}
  @override
  Future<void> saveMarkdown(String source) async {
    if (conflict) throw NotesConflict();
    writes++;
    markdown = source;
  }
}

class _Store extends NotesStore {
  final notes = <NoteEntry>[];
  @override
  Future<List<NoteEntry>> load() async => notes;
  @override
  Future<BookNotes> create(String title) async {
    final book = _MemoryNotes()..markdown = '# $title';
    notes.add(NoteEntry(book, DateTime.now(), ''));
    return book;
  }

  @override
  Future<void> open(BookNotes book) async {}
}

void main() {
  testWidgets(
    'folding preserves the draft and selection and avoids the hinge',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(820, 800);
      addTearDown(tester.view.reset);
      final key = GlobalKey<MarkdownPaneState>();
      final notes = _MemoryNotes();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) {
              final media = MediaQuery.of(ctx);
              return MediaQuery(
                data: media.copyWith(
                  displayFeatures: media.size.width > 700
                      ? const [
                          DisplayFeature(
                            bounds: Rect.fromLTWH(380, 0, 20, 800),
                            type: DisplayFeatureType.hinge,
                            state: DisplayFeatureState.postureHalfOpened,
                          ),
                        ]
                      : const [],
                ),
                child: Scaffold(
                  body: MarkdownPane(
                    key: key,
                    book: notes,
                    onMarksChanged: () {},
                    reader: const SizedBox.expand(key: ValueKey('reader')),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await key.currentState!.toggle();
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      expect(tester.getRect(field).left, greaterThanOrEqualTo(400));
      expect(
        tester.getRect(find.byKey(const ValueKey('reader'))).right,
        lessThanOrEqualTo(380),
      );
      await tester.enterText(field, 'Draft **text**');
      final input = tester.widget<TextField>(field).controller!;
      input.selection = const TextSelection(baseOffset: 2, extentOffset: 5);
      final draft = input.value;
      for (final width in [360.0, 820.0]) {
        tester.view.physicalSize = Size(width, 800);
        await tester.pump();
        expect(tester.widget<TextField>(field).controller!.value, draft);
        expect(
          find.byTooltip(width < 720 ? 'Back to book' : 'Close Markdown'),
          findsOneWidget,
        );
      }
      await tester.pump(const Duration(seconds: 1));
      expect(notes.markdown, draft.text);
    },
  );

  testWidgets(
    'viewer edits blocks, comments and new paragraphs without changing highlight data',
    (tester) async {
      final book = _MemoryNotes();
      final note = BookNote({
        'pages': [
          {'page': 4, 'start': 2, 'end': 7},
        ],
      }, 'Words');
      final link = LinkedQuote.fromNote(book, 'a.pdf', 'Page 4', note);
      final source =
          '# Heading\n\nFirst\n\n${note.block("Comment", linkedPassage: link.markdown)}';
      book.markdown = source;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MarkdownPane.standalone(notes: book)),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tapText(String label) async {
        await tester.tap(find.text(label, findRichText: true).last);
        await tester.pumpAndSettle();
      }

      await tapText('First');
      await tester.enterText(find.byType(TextField), '**Revised**');
      await tester.pump();
      await tapText('Comment');
      expect(find.text('Revised', findRichText: true), findsWidgets);
      await tester.enterText(find.byType(TextField), 'Another comment');
      await tester.pump(const Duration(seconds: 1));
      final updated = source
          .replaceFirst('First', '**Revised**')
          .replaceFirst('Comment', 'Another comment');
      expect(book.markdown, updated);
      await tester.tap(find.byTooltip('Finish editing'));
      await tester.pumpAndSettle();
      await tapText('＋ Add paragraph');
      await tester.enterText(find.byType(TextField), 'End');
      await tester.pump(const Duration(seconds: 1));
      expect(book.markdown, '$updated\n\nEnd');
      expect(LinkedQuote.parse(book.markdown).single.href, link.href);
      await tester.tap(find.byTooltip('Edit Markdown'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        book.markdown,
      );
    },
  );

  testWidgets(
    'inserting a saved highlight reuses its link and preserves the comment',
    (tester) async {
      final book = _MemoryNotes();
      final note = BookNote({
        'pages': [
          {'page': 4, 'start': 2, 'end': 7},
        ],
      }, 'Words');
      final link = LinkedQuote.fromNote(book, 'a.pdf', 'Page 4', note);
      final source = note.block('My comment', linkedPassage: link.markdown);
      book.markdown = source;
      final key = GlobalKey<MarkdownPaneState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MarkdownPane.standalone(key: key, notes: book),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Edit Markdown'));
      await tester.pumpAndSettle();
      await key.currentState!.insertQuote(link);
      await tester.pump();
      final editor = tester
          .widget<TextField>(find.byType(TextField))
          .controller!;
      expect(editor.text, source);
      expect(LinkedQuote.parse(editor.text), hasLength(1));
      expect(book.writes, 0);
      await key.currentState!.insertQuote(
        const LinkedQuote('test', 'source', 'Page 5', 'Words', [
          [5, 2, 7],
        ]),
      );
      await key.currentState!.flush();
      expect(LinkedQuote.parse(book.markdown), hasLength(2));
      expect(book.markdown, contains(source));
    },
  );

  testWidgets(
    'preview renders highlights and follows the display label without altering source',
    (tester) async {
      final book = _MemoryNotes();
      final note = BookNote({
        'pages': [
          {'page': 4, 'start': 2, 'end': 7},
        ],
      }, 'Words');
      final link = LinkedQuote.fromNote(book, 'a.pdf', 'Page 4', note);
      final source =
          '# Reading\n\n${note.block("**Important**", linkedPassage: link.markdown)}';
      book.markdown = source;
      LinkedQuote? followed;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MarkdownPane.standalone(
              notes: book,
              onQuote: (q) async {
                followed = q;
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Reading', findRichText: true), findsWidgets);
      expect(find.text('Important', findRichText: true), findsWidgets);
      expect(find.textContaining('poliplay', findRichText: true), findsNothing);
      await tester.tap(find.text('Page 4', findRichText: true).last);
      await tester.pumpAndSettle();
      expect(followed?.ranges, link.ranges);
      await tester.tap(find.byTooltip('Edit Markdown'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        source,
      );
      expect(book.writes, 0);
    },
  );

  testWidgets('preview follows timestamp and photo links', (tester) async {
    const moment = MediaLink(
      kind: 'video',
      source: '0123456789abcdef',
      milliseconds: 754000,
      label: '12:34',
    );
    const photo = MediaLink(
      kind: 'photo',
      source: 'cccccccccccccccc',
      label: 'Sunset.jpg',
    );
    final book = _MemoryNotes()
      ..markdown = '# Scene\n\n${moment.markdown}\n\n${photo.markdown}';
    MediaLink? followed;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MarkdownPane.standalone(
            notes: book,
            linksLabel: 'Linked moments',
            onMediaLink: (link) async {
              followed = link;
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('12:34', findRichText: true).last);
    await tester.pumpAndSettle();
    expect(followed?.href, moment.href);
    await tester.tap(find.text('Linked moments'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Sunset.jpg'),
      ),
    );
    await tester.pumpAndSettle();
    expect(followed?.isPhoto, isTrue);
    expect(book.writes, 0);
  });

  for (final damaged in [true, false]) {
    testWidgets('unavailable quote stays readable (damaged anchor: $damaged)', (
      tester,
    ) async {
      final book = _MemoryNotes();
      final link = LinkedQuote(
        'edition',
        'source',
        'Chapter 1',
        'Keep this text',
        damaged
            ? [
                [1, -1, 0, 3, 5],
              ]
            : [
                [1, 1, 0, 3, 5],
              ],
      );
      book.markdown = link.markdown;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: MarkdownPane.standalone(notes: book)),
        ),
      );
      await tester.tap(find.text('Linked quotes'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('Chapter 1'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(damaged ? missingPassage : missingEdition),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip('Edit Markdown'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        link.markdown,
      );
      expect(book.writes, 0);
    });
  }

  testWidgets(
    'templates preserve selection and quotes open at the inserted passage',
    (tester) async {
      final book = _MemoryNotes()..markdown = 'Before selected after';
      final key = GlobalKey<MarkdownPaneState>();
      LinkedQuote? followed;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: MarkdownPane.standalone(
              key: key,
              notes: book,
              onQuote: (q) async {
                followed = q;
              },
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Edit Markdown'));
      await tester.pumpAndSettle();
      final editor = tester
          .widget<TextField>(find.byType(TextField))
          .controller!;
      editor.selection = const TextSelection(baseOffset: 7, extentOffset: 15);
      await tester.tap(find.text('Templates ▾'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cornell Notes'));
      await tester.pumpAndSettle();
      expect(editor.text, startsWith('Before selected\n\n## Cornell Notes'));
      expect(editor.text, endsWith(' after'));
      expect(editor.text, contains('### Cues or questions'));
      final cursor = editor.text.indexOf('### Summary');
      editor.selection = TextSelection.collapsed(offset: cursor);
      const quote = LinkedQuote(
        'edition',
        'source',
        'Chapter 2',
        'Selected passage',
        [
          [1, 2, 3, 4, 5],
        ],
      );
      await key.currentState!.insertBlock(quote.markdown);
      await tester.pump();
      expect(
        editor.text.indexOf('> Selected passage'),
        lessThan(editor.text.indexOf('### Summary')),
      );
      await tester.tap(find.text('Linked quotes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chapter 2'));
      await tester.pumpAndSettle();
      expect(followed?.text, 'Selected passage');
      expect(book.markdown, editor.text);
    },
  );

  testWidgets('Cornell can be selected when creating a standalone note', (
    tester,
  ) async {
    final store = _Store();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NotesLibrary(store: store)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('New note'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Blank note'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cornell Notes').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect(store.notes.single.book.markdown, contains('### Main notes'));
    expect(store.notes.single.book.markdown, contains('### Summary'));
  });

  testWidgets('create and reopen a note from Notes', (tester) async {
    final store = _Store();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: NotesLibrary(store: store)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('New note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Ideas');
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit Markdown'));
    await tester.pumpAndSettle();
    expect(find.text('# Ideas'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '# Ideas\nTry this');
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ListTile));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit Markdown'));
    await tester.pumpAndSettle();
    expect(find.text('# Ideas\nTry this'), findsOneWidget);
  });

  testWidgets('standalone editor flushes on back and stays open on conflict', (
    tester,
  ) async {
    final book = _MemoryNotes();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(),
                    body: MarkdownPane.standalone(notes: book),
                  ),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit Markdown'));
    await tester.pumpAndSettle();
    expect(find.text('# Title'), findsOneWidget);
    book.conflict = true;
    await tester.enterText(find.byType(TextField), 'draft');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('draft'), findsOneWidget);
    book.conflict = false;
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(book.markdown, 'draft');
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets(
    'split editor resizes, autosaves independently and restores both panes',
    (tester) async {
      final book = _MemoryNotes();
      final key = GlobalKey<MarkdownPaneState>();
      var builds = 0, turns = 0;
      final readerScroll = ScrollController();
      await tester.pumpWidget(
        MaterialApp(
          home: ReaderControls(
            enabled: true,
            turn: (_) => turns++,
            child: Scaffold(
              body: MarkdownPane(
                key: key,
                book: book,
                onMarksChanged: () {},
                reader: Builder(
                  builder: (_) {
                    builds++;
                    return ListView(
                      controller: readerScroll,
                      children: const [SizedBox(height: 3000)],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      readerScroll.jumpTo(150);
      await key.currentState!.toggle();
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      final width = tester.getSize(field).width;
      await tester.drag(
        find.byIcon(Icons.drag_indicator),
        const Offset(-75, 0),
      );
      await tester.pumpAndSettle();
      expect(tester.getSize(field).width, greaterThan(width));
      final before = builds;
      final draft = 'line\n' * 100;
      await tester.enterText(field, draft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(turns, 0);
      expect(book.markdown, draft);
      expect(book.writes, 1);
      expect(builds, before);
      final editor = tester.widget<TextField>(field);
      final selection = editor.controller!.selection;
      editor.scrollController!.jumpTo(220);
      await tester.pump();
      await key.currentState!.toggle();
      await tester.pumpAndSettle();
      expect(readerScroll.offset, 150);
      await key.currentState!.toggle();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).controller!.selection, selection);
      expect(tester.widget<TextField>(field).scrollController!.offset, 220);
      await tester.pumpWidget(const SizedBox());
      readerScroll.dispose();
    },
  );

  testWidgets('phone switches views and keeps a conflicting draft available', (
    tester,
  ) async {
    final book = _MemoryNotes();
    final key = GlobalKey<MarkdownPaneState>();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: MarkdownPane(
              key: key,
              book: book,
              onMarksChanged: () {},
              reader: const Text('Book'),
            ),
          ),
        ),
      ),
    );
    await key.currentState!.toggle();
    await tester.pumpAndSettle();
    expect(find.text('Book'), findsNothing);
    book.conflict = true;
    await tester.enterText(find.byType(TextField), 'draft');
    await tester.tap(find.byTooltip('Back to book'));
    await tester.pumpAndSettle();
    expect(find.text('draft'), findsOneWidget);
    expect(find.byTooltip('Reload from disk'), findsOneWidget);
    expect(book.writes, 0);
    await tester.tap(find.byTooltip('Reload from disk'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard and reload'));
    await tester.pumpAndSettle();
    expect(find.text('# Title'), findsOneWidget);
    await tester.tap(find.byTooltip('Back to book'));
    await tester.pumpAndSettle();
    expect(find.text('Book'), findsOneWidget);
  });

  testWidgets(
    'note preview and editor update font colors when changing themes including forest',
    (tester) async {
      final previousMode = display.colorMode;
      final previousEnabled = display.enabled;
      final previousContrast = display.device.has(DeviceOption.contrast);
      addTearDown(() {
        display.colorMode = previousMode;
        display.enabled = previousEnabled;
        display.device.set(DeviceOption.contrast, previousContrast);
        display.notifyListeners();
      });

      display.enabled = false;
      display.device.set(DeviceOption.contrast, false);
      display.colorMode = ColorMode.forest;

      final book = _MemoryNotes()
        ..markdown =
            '# Heading\n\nBody text with `code` and [link](https://example.com)\n\n> Quoted line';
      await tester.pumpWidget(
        ListenableBuilder(
          listenable: display,
          builder: (_, _) => MaterialApp(
            theme: appTheme(),
            home: Scaffold(body: MarkdownPane.standalone(notes: book)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Color? renderedColor(String text) {
        final rich = tester.widget<RichText>(
          find.textContaining(text, findRichText: true).first,
        );
        Color? findIn(InlineSpan span, Color? inherited) {
          final color = span.style?.color ?? inherited;
          if (span is TextSpan) {
            if ((span.text ?? '').contains(text)) return color;
            for (final child in span.children ?? const <InlineSpan>[]) {
              final found = findIn(child, color);
              if (found != null) return found;
            }
          }
          return null;
        }

        return findIn(rich.text, null);
      }

      // Forest theme: light ink on dark forest background.
      expect(renderedColor('Heading'), Palette.forest.ink);
      expect(renderedColor('Body text'), Palette.forest.ink);
      expect(renderedColor('code'), Palette.forest.ink);
      expect(renderedColor('Quoted line'), Palette.forest.ink);
      expect(renderedColor('link'), const Color(0xFF8FCBEF));
      final bodies = tester
          .widgetList<MarkdownBody>(find.byType(MarkdownBody))
          .toList();
      expect(bodies.first.styleSheet!.p!.color, Palette.forest.ink);

      // Switching theme live to Paper updates rendered note text colors.
      display.colorMode = ColorMode.paper;
      display.notifyListeners();
      await tester.pumpAndSettle();
      expect(renderedColor('Heading'), Palette.paperMode.ink);
      expect(renderedColor('Body text'), Palette.paperMode.ink);
      expect(renderedColor('link'), const Color(0xFF256791));

      // Raw editor mode follows theme changes too (Forest -> High contrast).
      display.colorMode = ColorMode.forest;
      display.notifyListeners();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Edit Markdown'));
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      expect(tester.widget<TextField>(field).style!.color, Palette.forest.ink);
      TextSpan editorSpan() {
        final editable = tester.widget<EditableText>(find.byType(EditableText));
        return editable.controller.buildTextSpan(
          context: tester.element(field),
          style: editable.style,
          withComposing: false,
        );
      }

      expect(
        editorSpan()
            .children!
            .cast<TextSpan>()
            .firstWhere((s) => s.text!.contains('Body text'))
            .style!
            .color,
        Palette.forest.ink,
      );

      display.device.set(DeviceOption.contrast, true);
      display.notifyListeners();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(field).style!.color, Colors.black);
      expect(
        editorSpan()
            .children!
            .cast<TextSpan>()
            .firstWhere((s) => s.text!.contains('Body text'))
            .style!
            .color,
        Colors.black,
      );
    },
  );
}
