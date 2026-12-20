import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/reader_controls.dart';

void main() {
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
}
