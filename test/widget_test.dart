import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/epub_reader_page.dart';
import 'package:poliplay/main.dart' show PhotoViewer;
import 'package:poliplay/photo_scanner.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/music_player_page.dart';
import 'package:poliplay/music_queue.dart';

void main() {
  test(
    'shuffle visits each song once and Previous retraces the same order',
    () {
      final songs = List.generate(
        5,
        (i) => LibraryMediaFile(path: '$i', name: '$i', kind: MediaKind.music),
      );
      final queue = MusicQueue()
        ..setLibrary(songs)
        ..select(songs[2])
        ..toggleShuffle();
      addTearDown(queue.dispose);
      final played = [queue.current];
      for (var i = 1; i < songs.length; i++) {
        queue.next();
        played.add(queue.current);
      }
      expect(played.first, songs[2]);
      expect(played, unorderedEquals(songs));
      expect(queue.hasNext, isFalse);
      for (final song in played.reversed.skip(1)) {
        queue.previous();
        expect(queue.current, song);
      }
      queue.toggleShuffle();
      queue.next();
      expect(queue.current, songs[3]);
      queue.next();
      queue.cycleRepeat();
      queue.next();
      expect(queue.current, songs.first);
      queue.previous();
      expect(queue.current, songs.last);
      queue.setLibrary([songs.last]);
      expect(queue.replayOnEnd, isTrue);
    },
  );

  testWidgets(
    'Music banner controls playback and advances the queue at phone width',
    (tester) async {
      const track = LibraryMediaFile(
        path: r'C:\Music\Björk #1.mp3',
        name: 'Björk #1.mp3',
        kind: MediaKind.music,
      );
      const next = LibraryMediaFile(
        path: r'C:\Music\next.mp3',
        name:
            'A very long song name that should truncate in a narrow window.mp3',
        kind: MediaKind.music,
      );
      const video = LibraryMediaFile(
        path: 'clip.mp4',
        name: 'clip.mp4',
        kind: MediaKind.video,
      );
      var currentPath = track.path;
      var ended = false;
      final calls = <MethodCall>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      final channel = playbackChannel;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'open') {
          currentPath = call.arguments['path'] as String;
          ended = false;
        }
        if (call.method == 'play') ended = false;
        return {
          'path': currentPath,
          'ended': ended,
          'playing': call.method != 'pause',
          'position': 1000,
          'duration': 60000,
          'seekable': true,
        };
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

      late MusicQueue queue;
      await tester.pumpWidget(
        MaterialApp(
          home: MusicShell(
            builder: (player) {
              queue = player;
              return const Scaffold(body: Text('Library'));
            },
          ),
        ),
      );
      queue.setLibrary(const [track, video, next]);
      queue.select(track);
      await tester.pump();
      await tester.pump();
      expect(find.text('Library'), findsOneWidget);
      expect(find.text(track.name), findsOneWidget);
      expect(tester.getBottomLeft(find.byType(MusicPlayerPage)).dy, 600);
      expect(
        tester.getSize(find.byType(MusicPlayerPage)).height,
        lessThan(100),
      );
      expect(calls.single.method, 'open');
      expect(calls.single.arguments['path'], track.path);
      await MusicPlayerPage.pauseForVideo();
      await tester.pump();
      expect(calls.last.method, 'pause');
      expect(queue.current, track);
      await tester.tap(find.byTooltip('Play'));
      await tester.pump();
      await tester.tap(find.byTooltip('Pause'));
      await tester.pump();
      await tester.tap(find.byTooltip('Play'));
      await tester.pump();
      final volume = find.byKey(const ValueKey('volume'));
      await tester.tap(volume);
      await tester.pump();
      expect(calls.last.method, 'settings');
      expect(calls.last.arguments['volume'], closeTo(0.5, 0.02));
      await tester.tap(find.byTooltip('Mute'));
      await tester.pump();
      expect(calls.last.arguments['muted'], true);
      await tester.tap(find.byType(Slider).first);
      await tester.pump();
      expect(calls.last.arguments['position'], closeTo(30000, 100));
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.view.physicalSize = const Size(360, 600);
      addTearDown(tester.view.resetPhysicalSize);
      await tester.pump();
      expect(calls.where((call) => call.method == 'open'), hasLength(1));
      await tester.tap(find.byTooltip('Next track'));
      await tester.pump();
      await tester.pump();
      expect(calls.last.arguments['path'], next.path);
      expect(calls.last.arguments['muted'], true);
      expect(calls.last.arguments['volume'], closeTo(0.5, 0.02));
      await tester.tap(find.byTooltip('Unmute'));
      await tester.pump();
      expect(calls.last.arguments['muted'], false);
      expect(calls.last.arguments['volume'], closeTo(0.5, 0.02));
      expect(find.text(next.name), findsOneWidget);
      await tester.tap(find.byTooltip('Next track'));
      await tester.pump();
      expect(currentPath, next.path);
      await tester.tap(find.byTooltip('Previous track'));
      await tester.pump();
      await tester.pump();
      expect(currentPath, track.path);
      await tester.tap(find.byTooltip('Previous track'));
      await tester.pump();
      expect(currentPath, track.path);

      ended = true;
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      await tester.pump();
      expect(currentPath, next.path);
      expect(find.text(next.name), findsOneWidget);
      ended = true;
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.text('Finished'), findsOneWidget);
      expect(currentPath, next.path);
      await tester.tap(find.byTooltip('Repeat: off'));
      await tester.pump();
      expect(queue.repeat, MusicRepeatMode.all);
      await tester.tap(find.byTooltip('Next track'));
      await tester.pump();
      await tester.pump();
      expect(currentPath, track.path);
      await tester.tap(find.byTooltip('Repeat: all'));
      await tester.pump();
      expect(calls.last.arguments['loop'], true);
      ended = true;
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(calls.last.method, 'play');
      expect(currentPath, track.path);
      await tester.tap(find.byTooltip('Repeat: one'));
      await tester.pump();
      expect(queue.repeat, MusicRepeatMode.off);
      expect(calls.last.arguments['loop'], false);
      await tester.tap(find.byTooltip('Shuffle: off'));
      await tester.pump();
      expect(queue.shuffle, isTrue);
      final navigator = Navigator.of(tester.element(find.text('Library')));
      tester.view.physicalSize = const Size(1280, 800);
      for (final page in const [
        EpubReaderPage(path: 'example.epub', title: 'Reader'),
        PhotoViewer(
          photo: LibraryPhoto(path: 'example.png', name: 'Photo'),
        ),
      ]) {
        navigator.push(MaterialPageRoute<void>(builder: (_) => page));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        expect(find.byWidget(page), findsOneWidget);
        expect(
          tester.getBottomLeft(find.byWidget(page)).dy,
          tester.getTopLeft(find.byType(MusicPlayerPage)).dy,
        );
        expect(find.byTooltip('Shuffle: on'), findsOneWidget);
        expect(find.text(track.name), findsOneWidget);
        await tester.tap(find.byTooltip('Pause'));
        await tester.pump();
        await tester.tap(find.byTooltip('Play'));
        await tester.pump();
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip('Collapse player'));
      await tester.pump();
      expect(find.byType(Slider), findsNothing);
      final before = calls.length;
      await tester.pump(const Duration(seconds: 3));
      expect(calls, hasLength(before));
      await tester.tap(find.byTooltip('Expand player'));
      await tester.pump();
      queue.setReading(true);
      await tester.pump();
      await tester.pump(const Duration(seconds: 3));
      expect(calls, hasLength(before));
      Future<void> native(String method) async {
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(MethodCall(method)),
          (_) {},
        );
        await tester.pump();
        await tester.pump();
      }

      await native('interrupt');
      expect(calls.last.method, 'pause');
      await native('play');
      expect(calls.last.method, 'play');
      await native('next');
      expect(currentPath, next.path);
      await native('previous');
      expect(currentPath, track.path);
      ended = true;
      await native('refresh');
      expect(currentPath, next.path);
      queue.setReading(false);
      await tester.pump();
      await tester.tap(find.byTooltip('Stop'));
      await tester.pump();
      expect(
        calls
            .map((call) => call.method)
            .where((name) => name != 'state' && name != 'settings'),
        [
          'open',
          'pause',
          'play',
          'pause',
          'play',
          'seek',
          'open',
          'open',
          'open',
          'open',
          'play',
          'pause',
          'play',
          'pause',
          'play',
          'pause',
          'play',
          'open',
          'open',
          'open',
          'stop',
        ],
      );
      expect(find.byType(MusicPlayerPage), findsNothing);
      expect(find.text('Library'), findsOneWidget);
    },
  );
}
