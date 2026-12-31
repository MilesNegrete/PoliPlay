import 'dart:io';

import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/music_player_page.dart';
import 'package:poliplay/music_queue.dart';
import 'package:poliplay/video_history.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/device.dart';
import 'package:poliplay/eink.dart';
import 'package:poliplay/reader_controls.dart';
import 'package:flutter/services.dart';

void main() {
  testWidgets('soundtrack resumes and hands its exact position back to video', (
    tester,
  ) async {
    display.enabled = true;
    const movie = LibraryMediaFile(
      path: 'movie.mp4',
      name: 'Movie',
      kind: MediaKind.video,
    );
    final history = VideoHistory();
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      playbackChannel,
      (call) async {
        calls.add(call);
        return {
          'path': call.method == 'stop' ? null : movie.path,
          'position': call.method == 'pause' ? 17543 : 12000,
          'playing': call.method == 'open',
          'duration': 60000,
          'seekable': true,
        };
      },
    );
    late MusicQueue queue;
    await tester.pumpWidget(
      MaterialApp(
        theme: inkTheme(),
        home: MusicShell(
          builder: (q) {
            queue = q;
            return const Scaffold();
          },
        ),
      ),
    );
    queue.videoHistory = history;
    queue.showVideo = () =>
        MusicPlayerPage.pauseForVideo(releaseSoundtrack: true);
    queue.select(movie, from: [movie], offset: 12000);
    await tester.pumpAndSettle();
    expect(calls.first.arguments['offset'], 12000);
    expect(queue.current, movie);
    await tester.tap(find.byTooltip('Play video'));
    await tester.pumpAndSettle();
    expect(history.resume(movie.path).inMilliseconds, 17543);
    expect(queue.current, isNull);
    expect(
      calls.map((c) => c.method),
      containsAllInOrder(['open', 'pause', 'stop']),
    );
    await tester.pumpWidget(const SizedBox());
  });
  test('device settings survive restart and rapid edits', () async {
    final dir = await Directory.systemTemp.createTemp('poliplay-display');
    addTearDown(() => dir.delete(recursive: true));
    final initial = DisplaySettings(directory: dir)
      ..enabled = true
      ..volume = true
      ..heavy = false
      ..video = VideoChoice.audio
      ..covers = CoverStyle.grayscale;
    final first = initial.update();
    initial.seconds = 30;
    await Future.wait([first, initial.update()]);
    final restored = DisplaySettings(directory: dir);
    await restored.load();
    expect(restored.enabled, isTrue);
    expect(restored.volume, isTrue);
    expect(restored.heavy, isFalse);
    expect(restored.video, VideoChoice.audio);
    expect(restored.covers, CoverStyle.grayscale);
    expect(restored.seconds, 30);
  });
  test('color mode survives restart and yields to high contrast', () async {
    final dir = await Directory.systemTemp.createTemp('poliplay-color');
    addTearDown(() => dir.delete(recursive: true));
    final initial = DisplaySettings(directory: dir)..colorMode = ColorMode.oled;
    await initial.update();
    final restored = DisplaySettings(directory: dir);
    await restored.load();
    expect(restored.colorMode, ColorMode.oled);
    expect(restored.palette.paper, Colors.black);
    restored.device.set(DeviceOption.contrast, true);
    expect(restored.palette.paper, Colors.white);
    expect(restored.palette.ink, Colors.black);
  });
  testWidgets('appearance options fit a narrow Android screen', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    display.enabled = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: inkTheme(),
        home: const Scaffold(body: Text('Library')),
      ),
    );
    showDisplaySettings(tester.element(find.text('Library')));
    await tester.pumpAndSettle();
    expect(find.text('Ask every time'), findsOneWidget);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Appearance'), findsNothing);
  });
  tearDown(() {
    display.enabled = false;
    display.video = VideoChoice.ask;
    display.seconds = 15;
    display.colorMode = ColorMode.paper;
    display.device.set(DeviceOption.contrast, false);
  });
  test('position throttling follows playback boundaries and static mode', () {
    expect(display.defer(0, 2000), isFalse);
    display.enabled = true;
    expect(display.defer(2000, 14999), isTrue);
    expect(display.defer(14999, 15000), isFalse);
    display.seconds = 0;
    expect(display.defer(0, 100000), isTrue);
  });
  testWidgets('video choices are explicit and standard mode bypasses warning', (
    tester,
  ) async {
    display.enabled = true;
    VideoChoice? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: inkTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await chooseVideo(context);
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    Future<void> open() async {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
    }

    for (final entry in {
      'Play audio only': VideoChoice.audio,
      'Play video': VideoChoice.video,
      'Cancel': null,
    }.entries) {
      await open();
      expect(find.text('Play video on E Ink?'), findsOneWidget);
      await tester.tap(find.text(entry.key));
      await tester.pumpAndSettle();
      expect(result, entry.value);
    }
    for (final mode in [VideoChoice.audio, VideoChoice.video]) {
      display.video = mode;
      await open();
      expect(result, mode);
      expect(find.byType(AlertDialog), findsNothing);
    }
    display.video = VideoChoice.audio;
    display.enabled = false;
    await open();
    expect(result, VideoChoice.video);
  });
  testWidgets('physical page keys turn pages only in E Ink mode', (
    tester,
  ) async {
    final turns = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderControls(
          enabled: true,
          turn: turns.add,
          child: const SizedBox(),
        ),
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    expect(turns, isEmpty);
    display.enabled = true;
    await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
    await tester.sendKeyEvent(LogicalKeyboardKey.pageUp);
    expect(turns, [1, -1]);
  });
}
