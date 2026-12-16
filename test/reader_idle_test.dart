import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:galley/galley.dart';
import 'package:poliplay/epub_reader_page.dart';

void main() {
  // Galley's worker isolate requires a real clock.
  final binding = LiveTestWidgetsFlutterBinding.ensureInitialized()
    ..framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.onlyPumps;

  testWidgets('static EPUB settles after opening and navigation', (
    tester,
  ) async {
    final path = File('test/fixtures/pages.epub').absolute.path;
    await tester.pumpWidget(
      MaterialApp(
        home: EpubReaderPage(path: path, title: 'Test'),
      ),
    );
    final controller = tester
        .widget<GalleyReader>(find.byType(GalleyReader))
        .controller;

    Future<void> settle(int page) async {
      final elapsed = Stopwatch()..start();
      for (var i = 0; i < 250; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        final state = controller.value;
        if (elapsed.elapsedMilliseconds > 700 &&
            state.page == page &&
            state.layoutComplete &&
            !binding.hasScheduledFrame) {
          break;
        }
      }
      expect(controller.value.layoutComplete, isTrue);
      expect(controller.value.page, page, reason: controller.value.toString());
      expect(binding.hasScheduledFrame, isFalse);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(binding.hasScheduledFrame, isFalse);
    }

    await settle(1);
    await tester.tap(find.byTooltip('Next page'));
    await settle(2);
    await tester.tap(find.byTooltip('Previous page'));
    await settle(1);
    await tester.tap(find.byTooltip('Reader settings'));
    await tester.pumpAndSettle();
    final slider = find.byType(Slider);
    final before = controller.preferences.fontSize!.value;
    final drag = await tester.startGesture(tester.getCenter(slider));
    await drag.moveBy(const Offset(80, 0));
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.widget<Slider>(slider).value, greaterThan(before));
    expect(controller.preferences.fontSize!.value, before);
    await drag.up();
    await tester.pump();
    expect(controller.preferences.fontSize!.value, greaterThan(before));
    await tester.tapAt(const Offset(10, 10));
    await settle(1);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
