import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/reader_controls.dart';

void main() {
  testWidgets('last page prompts once and allows an explicit retry', (
    tester,
  ) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      MaterialApp(navigatorKey: navigator, home: const SizedBox()),
    );
    final advance = navigator.currentState!.push<bool>(
      MaterialPageRoute(builder: (_) => const _TestReader()),
    );
    await tester.pumpAndSettle();
    expect(find.text('Book Two'), findsNothing);
    await tester.tap(find.text('Forward'));
    await tester.pumpAndSettle();
    expect(find.text('Book Two'), findsOneWidget);
    await tester.tap(find.text('Stay here'));
    await tester.pumpAndSettle();
    expect(find.text('Book Two'), findsNothing);
    await tester.tap(find.text('Forward'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open next book'));
    await tester.pumpAndSettle();
    expect(await advance, isTrue);
  });

  test('only outer page strips turn pages', () {
    expect(edgeDirection(20, 100), -1);
    expect(edgeDirection(50, 100), 0);
    expect(edgeDirection(80, 100), 1);
    expect(edgeDirection(101, 100), 0);
  });
  testWidgets('arrow keys only turn visible, active readers once per press', (
    tester,
  ) async {
    final turns = <int>[];
    Widget app(bool enabled) => MaterialApp(
      home: ReaderControls(
        enabled: enabled,
        turn: turns.add,
        child: const Scaffold(body: Text('Reading')),
      ),
    );
    await tester.pumpWidget(app(true));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(turns, [-1, 1]);
    final context = tester.element(find.text('Reading'));
    showDialog<void>(
      context: context,
      builder: (_) => const AlertDialog(title: Text('Settings')),
    );
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(turns, [-1, 1]);
    Navigator.pop(context);
    await tester.pumpAndSettle();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    expect(turns, [-1, 1, 1]);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(turns, [-1, 1, 1]);
    await tester.pumpWidget(app(false));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpWidget(const SizedBox());
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    expect(turns, [-1, 1, 1]);
  });

  testWidgets('Ctrl/Cmd+F triggers onFind when active', (tester) async {
    var finds = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderControls(
          enabled: true,
          turn: (_) {},
          onFind: () => finds++,
          child: const Scaffold(body: TextField()),
        ),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final modifier = Platform.isMacOS
        ? LogicalKeyboardKey.metaLeft
        : LogicalKeyboardKey.controlLeft;
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(modifier);
    expect(finds, 1);

    // Works even while a text field has focus (e.g. re-focusing the find box).
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyDownEvent(modifier);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(modifier);
    expect(finds, 2);
  });
}

class _TestReader extends StatefulWidget {
  const _TestReader();

  @override
  State<_TestReader> createState() => _TestReaderState();
}

class _TestReaderState extends State<_TestReader>
    with NextBookPrompt<_TestReader> {
  @override
  String get nextTitle => 'Book Two';

  @override
  bool atBookEnd = false;

  @override
  Widget build(BuildContext context) {
    checkBookEnd();
    return Scaffold(
      body: TextButton(
        onPressed: atBookEnd
            ? promptNextBook
            : () => setState(() => atBookEnd = true),
        child: const Text('Forward'),
      ),
    );
  }
}
