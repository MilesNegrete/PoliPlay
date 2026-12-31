import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/cbz_reader_page.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

void main() {
  test(
    'two-page comic navigation pairs pages and handles an odd final page',
    () {
      expect(comicSpread(1, 5, paired: true), (first: 1, last: 2));
      expect(comicSpread(2, 5, paired: true), (first: 1, last: 2));
      expect(comicSpread(5, 5, paired: true), (first: 5, last: 5));
      expect(comicSpread(2, 5, paired: false), (first: 2, last: 2));
    },
  );

  testWidgets('CBZ reader opens pages and turns forward', (tester) async {
    final root = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('poliplay-cbz-reader-'),
    ))!;
    addTearDown(() => root.delete(recursive: true));
    final archive = Archive()
      ..addFile(ArchiveFile.bytes('1.png', _png))
      ..addFile(ArchiveFile.bytes('2.png', _png));
    final file = File('${root.path}/Pages.cbz');
    await tester.runAsync(
      () => file.writeAsBytes(ZipEncoder().encode(archive)),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: CbzReaderPage(path: file.path, title: 'Pages', source: file.path),
      ),
    );
    for (var i = 0; i < 50 && find.text('1 / 2').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.byTooltip('Set as cover'), findsOneWidget);
    await tester.tap(find.byTooltip('Next page'));
    await tester.pump();
    expect(find.text('2 / 2'), findsOneWidget);
  });
}
