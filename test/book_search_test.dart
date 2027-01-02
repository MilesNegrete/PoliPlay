import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdfrx/pdfrx.dart';
import 'package:poliplay/book_search.dart';
import 'package:poliplay/epub_reader_page.dart';
import 'package:poliplay/pdf_reader_page.dart';
import 'package:poliplay/reader_state_store.dart';

Uint8List _minimalEpub() {
  const container = '''<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''';
  const opf = '''<?xml version="1.0" encoding="UTF-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:identifier id="id">urn:uuid:search-test-book</dc:identifier>
    <dc:title>Lantern Book</dc:title>
    <dc:language>en</dc:language>
  </metadata>
  <manifest>
    <item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
    <item id="ch2" href="ch2.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine>
    <itemref idref="ch1"/>
    <itemref idref="ch2"/>
  </spine>
</package>''';
  const nav = '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops">
  <body>
    <nav epub:type="toc">
      <ol>
        <li><a href="ch1.xhtml">Harbor Dawn</a></li>
        <li><a href="ch2.xhtml">Night Crossing</a></li>
      </ol>
    </nav>
  </body>
</html>''';
  const ch1 = '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
  <body>
    <h1>Harbor Dawn</h1>
    <p>A brass lantern swung beside the wooden pier while gulls circled overhead.</p>
  </body>
</html>''';
  const ch2 = '''<?xml version="1.0" encoding="UTF-8"?>
<html xmlns="http://www.w3.org/1999/xhtml">
  <body>
    <h1>Night Crossing</h1>
    <p>Far across the bay, another lantern flickered against the fog.</p>
  </body>
</html>''';

  final archive = Archive()
    ..addFile(ArchiveFile.string('mimetype', 'application/epub+zip'))
    ..addFile(ArchiveFile.string('META-INF/container.xml', container))
    ..addFile(ArchiveFile.string('OEBPS/content.opf', opf))
    ..addFile(ArchiveFile.string('OEBPS/nav.xhtml', nav))
    ..addFile(ArchiveFile.string('OEBPS/ch1.xhtml', ch1))
    ..addFile(ArchiveFile.string('OEBPS/ch2.xhtml', ch2));
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Uint8List _textPdf(List<String> pages) {
  final pdf = StringBuffer('%PDF-1.4\n');
  final offsets = <int>[];
  void addObj(String body) {
    offsets.add(pdf.length);
    pdf.writeln('${offsets.length} 0 obj\n$body\nendobj');
  }

  // 1: Catalog, 2: Pages, 3: Helvetica font, then per page: Page + Contents.
  final pageIds = [for (var i = 0; i < pages.length; i++) 4 + i * 2];
  addObj('<< /Type /Catalog /Pages 2 0 R >>');
  addObj(
    '<< /Type /Pages /Kids [${pageIds.map((id) => '$id 0 R').join(' ')}] /Count ${pages.length} >>',
  );
  addObj('<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>');
  for (var i = 0; i < pages.length; i++) {
    final contentId = 5 + i * 2;
    addObj(
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 300 200] '
      '/Resources << /Font << /F1 3 0 R >> >> /Contents $contentId 0 R >>',
    );
    final escaped = pages[i].replaceAll('(', r'\(').replaceAll(')', r'\)');
    final stream = 'BT /F1 14 Tf 20 120 Td ($escaped) Tj ET\n';
    addObj('<< /Length ${stream.length} >>\nstream\n${stream}endstream');
  }
  final xref = pdf.length;
  pdf.writeln('xref\n0 ${offsets.length + 1}\n0000000000 65535 f ');
  for (final offset in offsets) {
    pdf.writeln('${offset.toString().padLeft(10, "0")} 00000 n ');
  }
  pdf.writeln(
    'trailer\n<< /Size ${offsets.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF',
  );
  return Uint8List.fromList(ascii.encode(pdf.toString()));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory pdfCache;
  setUpAll(() async {
    pdfCache = await Directory.systemTemp.createTemp('poliplay-pdfrx-cache-');
    ReaderStateStore.directoryOverride = pdfCache;
    Pdfrx.cacheDirectoryPath = pdfCache.path;
    await pdfrxFlutterInitialize();
  });
  tearDownAll(() async {
    ReaderStateStore.directoryOverride = null;
    if (await pdfCache.exists()) {
      await pdfCache.delete(recursive: true);
    }
  });

  setUp(ReaderStateStore.resetQueueForTest);

  test('pdfSearchMatch normalizes whitespace and preserves match offsets', () {
    final middle = pdfSearchMatch(
      pageNumber: 7,
      contextText: 'before\nlantern\tafter',
      contextStart: 10,
      matchStart: 17,
      matchEnd: 24,
      pageTextLength: 60,
    );
    expect(middle.location, 'Page 7');
    expect(middle.excerpt, '…before lantern after…');
    expect(
      middle.excerpt.substring(middle.matchStart, middle.matchEnd),
      'lantern',
    );

    final whole = pdfSearchMatch(
      pageNumber: 1,
      contextText: 'lantern',
      contextStart: 0,
      matchStart: 0,
      matchEnd: 7,
      pageTextLength: 7,
    );
    expect(whole.excerpt, 'lantern');
    expect(whole.excerpt.substring(whole.matchStart, whole.matchEnd), 'lantern');
  });

  testWidgets('BookSearchBar navigates matches, lists excerpts, and fits narrow widths', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final controller = TextEditingController(text: 'lantern');
    final focusNode = FocusNode();
    addTearDown(() {
      controller.dispose();
      focusNode.dispose();
    });

    const matches = [
      BookSearchMatch(
        location: 'Chapter 1',
        excerpt: 'A brass lantern swung beside the pier.',
        matchStart: 8,
        matchEnd: 15,
      ),
      BookSearchMatch(
        location: 'Chapter 2',
        excerpt: 'Another lantern flickered in the fog.',
        matchStart: 8,
        matchEnd: 15,
      ),
    ];

    var current = 0;
    var closed = false;
    String? lastQuery;

    await tester.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => Scaffold(
            body: BookSearchBar(
              controller: controller,
              focusNode: focusNode,
              matches: matches,
              currentIndex: current,
              searching: false,
              truncated: true,
              onQueryChanged: (q) => lastQuery = q,
              onSubmitted: (_) {},
              onPrevious: () =>
                  setState(() => current = (current - 1) % matches.length),
              onNext: () =>
                  setState(() => current = (current + 1) % matches.length),
              onSelect: (index) => setState(() => current = index),
              onClose: () => closed = true,
            ),
          ),
        ),
      ),
    );

    expect(find.text('1 / 2+'), findsOneWidget);
    await tester.tap(find.byTooltip('Next match'));
    await tester.pump();
    expect(find.text('2 / 2+'), findsOneWidget);

    await tester.tap(find.byTooltip('Previous match'));
    await tester.pump();
    expect(find.text('1 / 2+'), findsOneWidget);

    await tester.tap(find.byTooltip('Show matches'));
    await tester.pump();
    expect(find.text('Chapter 1'), findsOneWidget);
    expect(find.text('Chapter 2'), findsOneWidget);

    await tester.tap(find.text('Chapter 2'));
    await tester.pump();
    expect(current, 1);
    expect(find.text('Chapter 1'), findsNothing);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump();
    expect(controller.text, isEmpty);
    expect(lastQuery, '');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(closed, isTrue);
  });

  testWidgets('EpubReaderPage finds matches across chapters and jumps between them', (
    tester,
  ) async {
    late Directory folder;
    late File epubFile;
    await tester.runAsync(() async {
      folder = await Directory.systemTemp.createTemp('poliplay-epub-search-');
      epubFile = File('${folder.path}/lantern.epub');
      await epubFile.writeAsBytes(_minimalEpub());
    });
    addTearDown(() async {
      EpubReaderPage.clearRecent();
      await tester.runAsync(() => folder.delete(recursive: true));
    });

    await tester.pumpWidget(
      MaterialApp(
        home: EpubReaderPage(path: epubFile.path, title: 'Lantern Book'),
      ),
    );

    // Wait for galley's async book open and initial pagination.
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      final button = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.search),
      );
      if (button.onPressed != null) break;
    }
    expect(
      find.textContaining('Could not open'),
      findsNothing,
      reason: 'Book failed to open',
    );

    await tester.tap(find.byTooltip('Find in book'));
    await tester.pump();
    expect(find.byType(BookSearchBar), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'lantern');
    await tester.testTextInput.receiveAction(TextInputAction.search);

    for (var i = 0; i < 40; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      if (find.text('1 / 2').evaluate().isNotEmpty) break;
    }
    expect(find.text('1 / 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Next match'));
    await tester.pump();
    expect(find.text('2 / 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Show matches'));
    await tester.pump();
    expect(find.text('Harbor Dawn'), findsOneWidget);
    expect(find.text('Night Crossing'), findsOneWidget);

    await tester.tap(find.text('Harbor Dawn'));
    await tester.pump();
    expect(find.text('1 / 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Close find'));
    await tester.pump();
    expect(find.byType(BookSearchBar), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });

  test('PDF pages extract searchable text across multiple pages', () async {
    final folder = await Directory.systemTemp.createTemp('poliplay-pdf-search-');
    addTearDown(() => folder.delete(recursive: true));

    final file = await File('${folder.path}/lantern.pdf').writeAsBytes(
      _textPdf([
        'A brass lantern swung beside the pier.',
        'Another lantern flickered in the fog.',
      ]),
    );
    final doc = await PdfDocument.openFile(file.path);
    addTearDown(doc.dispose);
    expect(doc.pages.length, 2);

    final matches = <BookSearchMatch>[];
    for (final page in doc.pages) {
      final text = await page.loadText();
      expect(text, isNotNull);
      for (final found in RegExp(
        'lantern',
        caseSensitive: false,
      ).allMatches(text!.fullText)) {
        matches.add(
          pdfSearchMatch(
            pageNumber: page.pageNumber,
            contextText: text.fullText,
            contextStart: 0,
            matchStart: found.start,
            matchEnd: found.end,
            pageTextLength: text.fullText.length,
          ),
        );
      }
    }
    expect(matches.length, 2);
    expect(matches.map((m) => m.location), ['Page 1', 'Page 2']);
    expect(
      matches.first.excerpt.substring(
        matches.first.matchStart,
        matches.first.matchEnd,
      ),
      'lantern',
    );
  });

  testWidgets('PdfReaderPage finds matches across pages and steps between them', (
    tester,
  ) async {
    late Directory folder;
    late File pdfFile;
    await tester.runAsync(() async {
      folder = await Directory.systemTemp.createTemp('poliplay-pdf-ui-search-');
      pdfFile = File('${folder.path}/lantern.pdf');
      await pdfFile.writeAsBytes(
        _textPdf([
          'A brass lantern swung beside the pier.',
          'Another lantern flickered in the fog.',
        ]),
      );
    });
    addTearDown(() async {
      await tester.runAsync(() => folder.delete(recursive: true));
    });

    await tester.pumpWidget(
      MaterialApp(
        home: PdfReaderPage(
          path: pdfFile.path,
          title: 'Lantern PDF',
          source: pdfFile.path,
        ),
      ),
    );

    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      final button = tester.widget<IconButton>(
        find.widgetWithIcon(IconButton, Icons.search),
      );
      if (button.onPressed != null) break;
    }
    expect(find.byType(PdfViewer), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.search))
          .onPressed,
      isNotNull,
    );

    await tester.tap(find.byTooltip('Find in book'));
    await tester.pump();
    expect(find.byType(BookSearchBar), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'lantern');
    await tester.testTextInput.receiveAction(TextInputAction.search);

    Finder inSearchBar(String label) => find.descendant(
      of: find.byType(BookSearchBar),
      matching: find.text(label),
    );

    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      if (inSearchBar('1 / 2').evaluate().isNotEmpty) break;
    }
    expect(inSearchBar('1 / 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Next match'));
    await tester.pump();
    expect(inSearchBar('2 / 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Show matches'));
    await tester.pump();
    expect(inSearchBar('Page 1'), findsOneWidget);
    expect(inSearchBar('Page 2'), findsOneWidget);

    await tester.tap(inSearchBar('Page 1'));
    await tester.pump();
    expect(inSearchBar('1 / 2'), findsOneWidget);

    await tester.tap(find.byTooltip('Close find'));
    await tester.pump();
    expect(find.byType(BookSearchBar), findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();
  });
}
