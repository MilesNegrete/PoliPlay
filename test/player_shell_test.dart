import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/music_queue.dart';
import 'package:poliplay/music_player_page.dart';
import 'package:poliplay/media_scanner.dart';

void main() {
  testWidgets('resizing the expanded player retains the track and navigator', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(1240, 800);
    addTearDown(tester.view.reset);
    late MusicQueue queue;
    var opened = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      playbackChannel,
      (call) async {
        if (call.method == 'open') opened++;
        return {'path': 'song', 'playing': true};
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MusicShell(
          builder: (q) {
            queue = q;
            return const Scaffold(body: Text('My library'));
          },
        ),
      ),
    );
    const song = LibraryMediaFile(
      path: 'song',
      name: 'Track',
      kind: MediaKind.music,
    );
    queue
      ..setLibrary([song])
      ..select(song)
      ..toggleFullScreen();
    await tester.pumpAndSettle();
    expect(find.text('My library'), findsOneWidget);
    expect(find.byTooltip('Minimize player'), findsOneWidget);
    tester.view.physicalSize = const Size(360, 720);
    await tester.pumpAndSettle();
    expect(find.text('My library'), findsNothing);
    expect(opened, 1);
    queue.toggleFullScreen();
    await tester.pumpAndSettle();
    expect(find.text('My library'), findsOneWidget);
    expect(queue.current, song);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets(
    'Back pops inner routes, minimizes playback and keeps the same track',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.reset);
      late MusicQueue queue;
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        playbackChannel,
        (call) async {
          calls.add(call);
          return {'path': 'song', 'playing': true};
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MusicShell(
            builder: (q) {
              queue = q;
              return Scaffold(
                body: Builder(
                  builder: (c) => TextButton(
                    onPressed: () => Navigator.push(
                      c,
                      MaterialPageRoute<void>(
                        builder: (_) => const Scaffold(body: Text('Reader')),
                      ),
                    ),
                    child: const Text('Open'),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Reader'), findsNothing);
      const song = LibraryMediaFile(
        path: 'song',
        name: 'Title',
        kind: MediaKind.music,
      );
      queue
        ..setLibrary([song])
        ..select(song);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Full screen'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Minimize player'), findsOneWidget);
      await tester.tap(find.byTooltip('Playback speed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.5×'));
      await tester.pumpAndSettle();
      expect(
        calls.lastWhere((c) => c.method == 'speed').arguments['speed'],
        1.5,
      );
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Full screen'), findsOneWidget);
      expect(calls.where((c) => c.method == 'open'), hasLength(1));
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'phone banner hides Stop and full screen puts volume above the track',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(360, 720);
      addTearDown(tester.view.reset);
      late MusicQueue queue;
      final calls = <MethodCall>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        playbackChannel,
        (call) async {
          calls.add(call);
          return {'path': 'song', 'playing': true};
        },
      );
      await tester.pumpWidget(
        MaterialApp(
          home: MusicShell(
            builder: (q) {
              queue = q;
              return const Scaffold(body: Text('My library'));
            },
          ),
        ),
      );
      const song = LibraryMediaFile(
        path: 'song',
        name: 'Title',
        kind: MediaKind.music,
      );
      queue
        ..setLibrary([song])
        ..select(song);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Stop'), findsNothing);
      expect(find.byTooltip('Full screen'), findsOneWidget);
      await tester.tap(find.byTooltip('Full screen'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Stop'), findsOneWidget);
      expect(find.byIcon(Icons.close), findsOneWidget);
      final stop = tester.getCenter(find.byTooltip('Stop'));
      final minimize = tester.getCenter(find.byTooltip('Minimize player'));
      final volume = tester.getTopLeft(find.byKey(const ValueKey('volume')));
      expect(stop.dx, lessThan(minimize.dx));
      expect(stop.dy, lessThan(volume.dy));
      expect(minimize.dy, lessThan(volume.dy));
      expect(volume.dy, lessThan(tester.getTopLeft(find.text('Title')).dy));
      await tester.tap(find.byTooltip('Stop'));
      await tester.pumpAndSettle();
      expect(calls.where((c) => c.method == 'stop'), hasLength(1));
      expect(find.byType(MusicPlayerPage), findsNothing);
      expect(find.text('My library'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets('full screen Play next banner opens the queue', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 720);
    addTearDown(tester.view.reset);
    late MusicQueue queue;
    var path = 'one';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      playbackChannel,
      (call) async {
        if (call.method == 'open') path = call.arguments['path'] as String;
        return {'path': path, 'playing': true};
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MusicShell(
          builder: (q) {
            queue = q;
            return const Scaffold(body: Text('My library'));
          },
        ),
      ),
    );
    const first = LibraryMediaFile(
      path: 'one',
      name: 'First',
      kind: MediaKind.music,
    );
    const second = LibraryMediaFile(
      path: 'two',
      name: 'Second',
      kind: MediaKind.music,
    );
    queue
      ..setLibrary([first, second])
      ..select(first)
      ..toggleFullScreen();
    await tester.pumpAndSettle();
    expect(find.text('Play next'), findsOneWidget);
    expect(find.text('Second'), findsOneWidget);
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('play-next'))).dy,
      greaterThan(
        tester.getBottomLeft(find.byKey(const ValueKey('volume'))).dy,
      ),
    );
    expect(
      tester.getBottomLeft(find.byKey(const ValueKey('play-next'))).dy,
      lessThan(tester.getTopLeft(find.text('First')).dy),
    );
    await tester.tap(find.byKey(const ValueKey('play-next')));
    await tester.pumpAndSettle();
    expect(find.text('Queue'), findsOneWidget);
    expect(find.text('First'), findsWidgets);
    expect(find.text('Second'), findsWidgets);
    await tester.tap(find.text('Second').last);
    await tester.pumpAndSettle();
    expect(queue.current, second);
    expect(find.text('Queue'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
