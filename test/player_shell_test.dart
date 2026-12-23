import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:poliplay/music_queue.dart';
import 'package:poliplay/music_player_page.dart';
import 'package:poliplay/media_scanner.dart';

void main() {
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
}
