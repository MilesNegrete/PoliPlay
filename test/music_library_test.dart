import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/library_store.dart';
import 'package:poliplay/organization.dart';
import 'package:poliplay/artwork.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/music_library.dart';
import 'package:poliplay/music_queue.dart';

const first = LibraryMediaFile(
  path: '1.mp3',
  name: '1.mp3',
  kind: MediaKind.music,
  title: 'Low Tide',
  artist: 'Coast',
  album: 'Water',
  number: 1,
  indexed: true,
);
const second = LibraryMediaFile(
  path: '2.mp3',
  name: '2.mp3',
  kind: MediaKind.music,
  title: 'High Tide',
  artist: 'Coast',
  album: 'Water',
  number: 2,
  indexed: true,
);
const third = LibraryMediaFile(
  path: '3.mp3',
  name: 'Song.mp3',
  kind: MediaKind.music,
);
const songs = [second, first, third];

void main() {
  test(
    'service transitions preserve queue order and do not request playback',
    () {
      final queue = MusicQueue()
        ..setLibrary([first, second, third])
        ..select(first, offset: 5000);
      final request = queue.playRequest;
      expect(queue.followPlayback(second.path), isTrue);
      expect(queue.current, second);
      expect(queue.startOffset, isNull);
      expect(queue.playRequest, request);
      expect(queue.restorePaused, isTrue);
      expect(queue.followPlayback('unrelated'), isFalse);
      queue.next();
      expect(queue.current, third);
      expect(queue.restorePaused, isFalse);
    },
  );
  testWidgets('artwork grid plays filtered songs and exposes track actions', (
    tester,
  ) async {
    final queue = MusicQueue()..setLibrary(songs);
    final org = Organization(() async => throw Exception(), () {}, (_) {})
      ..artworkViews.add('music');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MusicLibrary(
            org: org,
            files: songs,
            queue: queue,
            onPlay: (song, tracks) => queue.select(song, from: tracks),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'coast');
    await tester.pumpAndSettle();
    expect(find.byType(ArtworkTile), findsNWidgets(2));
    await tester.tap(find.byTooltip('Details').first);
    await tester.pumpAndSettle();
    expect(find.text('File location'), findsOneWidget);
    expect(find.text(second.path), findsOneWidget);
    expect(queue.current, isNull);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(ArtworkTile).first);
    await tester.pumpAndSettle();
    expect(queue.order, [second, first]);
    await tester.longPress(find.byType(ArtworkTile).last);
    await tester.pumpAndSettle();
    expect(find.text('Edit Metadata'), findsOneWidget);
    expect(find.text('Play next'), findsOneWidget);
  });

  test(
    'old library entries retain their filename and tagged tracks round trip',
    () {
      const snapshot = LibrarySnapshot(
        folderPath: 'music',
        books: [],
        photos: [],
        mediaFiles: songs,
      );
      final restored = LibrarySnapshot.fromJson(snapshot.toJson());
      expect(restored.mediaFiles.last.displayName, 'Song.mp3');
      expect(restored.mediaFiles.first.matches('coAST'), isTrue);
      expect(restored.mediaFiles.first.album, 'Water');
      expect(restored.mediaFiles.first.number, 2);
    },
  );

  test(
    'queue, playlist, shuffle order and settings survive restart paused',
    () async {
      final dir = await Directory.systemTemp.createTemp('poliplay-queue');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/music.json');
      final queue = MusicQueue()..setLibrary(songs);
      await queue.restore(file);
      queue
        ..select(first)
        ..toggleShuffle()
        ..cycleRepeat()
        ..setVolume(.4)
        ..toggleMute()
        ..addToPlaylist('Mix', first)
        ..addToPlaylist('Mix', second)
        ..addToPlaylist('Mix', first)
        ..playNext(third)
        ..next()
        ..toggleCollapsed();
      await queue.saved;
      final restored = MusicQueue()..setLibrary(songs);
      await restored.restore(file);
      expect(restored.order, queue.order);
      expect(restored.current, third);
      expect(restored.restorePaused, isTrue);
      expect(restored.playlist('Mix'), [first, second]);
      expect(restored.volume, .4);
      expect(restored.muted && restored.collapsed && restored.shuffle, isTrue);
      expect(restored.repeat, MusicRepeatMode.all);
      restored
        ..previous()
        ..removeFromQueue(third)
        ..removeFromPlaylist('Mix', first);
      expect(restored.current, first);
      expect(restored.order, [first, second]);
      expect(restored.playlist('Mix'), [second]);
      await restored.saved;
      final rescanned = MusicQueue()..setLibrary([first]);
      await rescanned.restore(file);
      expect(rescanned.order, [first]);
      expect(rescanned.playlist('Mix'), isEmpty);
      rescanned.setLibrary(songs);
      expect(rescanned.playlist('Mix'), [second]);
    },
  );

  testWidgets('browse an album in track order, search and save a playlist', (
    tester,
  ) async {
    final queue = MusicQueue()..setLibrary(songs);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox.expand(
            child: MusicLibrary(
              files: songs,
              queue: queue,
              onPlay: (song, tracks) => queue.select(song, from: tracks),
            ),
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'coast');
    await tester.pump();
    expect(find.text('Song.mp3'), findsNothing);
    await tester.tap(find.text('Albums'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Water'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Low Tide'));
    await tester.pumpAndSettle();
    expect(queue.order, [first, second]);
    await tester.tap(find.byTooltip('Song options').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add to playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Road trip');
    await tester.tap(find.text('Create and add'));
    await tester.pumpAndSettle();
    expect(queue.playlist('Road trip'), [first]);
    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Road trip'));
    await tester.pumpAndSettle();
    expect(find.text('Low Tide'), findsOneWidget);
    expect(find.text('High Tide'), findsNothing);
  });
}
