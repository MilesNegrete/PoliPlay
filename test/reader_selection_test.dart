import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:galley/galley.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/reader_selection.dart';

void main() {
  testWidgets(
    'mouse selects across lines while taps and touch reach the page',
    (tester) async {
      int turns = 0, taps = 0, holds = 0;
      (DocumentPosition, DocumentPosition)? selected;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (_) => turns++,
                onLongPress: () => holds++,
                onTap: () => taps++,
              ),
              ReaderMouseSelection(
                positionAt: (p) =>
                    DocumentPosition(0, p.dy.round(), p.dx.round()),
                select: (a, b) => selected = (a, b),
              ),
            ],
          ),
        ),
      );
      const start = Offset(100, 100);
      for (final delta in [
        const Offset(100, 30),
        const Offset(-20, 90),
        const Offset(-70, 0),
      ]) {
        final mouse = await tester.startGesture(
          start,
          kind: PointerDeviceKind.mouse,
        );
        await mouse.moveBy(delta);
        await mouse.up();
        expect(selected, (
          const DocumentPosition(0, 100, 100),
          DocumentPosition(0, 100 + delta.dy.round(), 100 + delta.dx.round()),
        ));
      }
      expect(turns, 0);
      await tester.tapAt(start, kind: PointerDeviceKind.mouse);
      expect(taps, 1);
      await tester.dragFrom(start, const Offset(100, 0));
      expect(turns, 1);
      await tester.longPressAt(start);
      expect(holds, 1);
    },
  );
}
