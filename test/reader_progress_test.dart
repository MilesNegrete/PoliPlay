import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:galley/galley.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/mobi_reader.dart';
import 'package:poliplay/reader_progress.dart';

import 'mobi_reader_test.dart' show fixture;

void main() {
  testWidgets('tap seeks, drag previews and commits once on release', (
    tester,
  ) async {
    final seeks = <double>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: ReaderProgress(
              progress: 0.2,
              dark: false,
              onSeek: seeks.add,
            ),
          ),
        ),
      ),
    );
    final slider = find.byType(Slider);
    final center = tester.getCenter(slider);
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(seeks.single, closeTo(.5, .01));
    final gesture = await tester.startGesture(center);
    await gesture.moveBy(const Offset(200, 0));
    await tester.pump();
    expect(tester.widget<Slider>(slider).value, greaterThan(.7));
    expect(seeks, hasLength(1));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(seeks, hasLength(2));
    expect(seeks.last, greaterThan(.7));
  });

  testWidgets('progress targets real pages across chapters', (tester) async {
    final bytes = mobiToEpub(
      fixture(
        utf8.encode(
          '<p>First</p><mbp:pagebreak/><p>Middle</p><mbp:pagebreak/><p>Last</p>',
        ),
      ),
    );
    final book = (await tester.runAsync(() => EpubBook.fromBytes(bytes)))!;
    final controller = GalleyController();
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
    expect(controller.value.status, isA<ReaderReady>());
    await opening;
    expect(controller.value.estimatedTotalPages, 3);
    for (final (fraction, chapter) in [(0.0, 0), (.5, 1), (1.0, 2)]) {
      final position = await progressTarget(controller, fraction);
      expect(position?.spineIndex, chapter);
      final jump = controller.goTo(position!);
      await tester.pumpAndSettle();
      await jump;
      expect(controller.value.page, chapter + 1);
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
    await tester.runAsync(book.close);
  });
}
