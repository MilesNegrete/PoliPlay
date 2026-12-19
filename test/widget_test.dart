import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/music_player_page.dart';

void main() {
  testWidgets('Windows player opens a local path and controls the active track',
      (tester) async {
    const track = LibraryMediaFile(
      path: r'C:\Music\Björk #1.mp3',
      name: 'Björk #1.mp3',
      kind: MediaKind.music,
    );
    final calls = <MethodCall>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = MethodChannel('poliplay/windows_music');
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return {
        'path': track.path,
        'playing': call.method != 'pause',
        'position': 1000,
        'duration': 60000,
        'seekable': true,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(const MaterialApp(home: MusicPlayerPage(track: track)));
    await tester.pump();
    expect(calls.single.method, 'open');
    expect(calls.single.arguments['path'], track.path);
    await tester.tap(find.text('Pause'));
    await tester.pump();
    await tester.tap(find.text('Play'));
    await tester.pump();
    await tester.tap(find.byType(Slider));
    await tester.pump();
    expect(calls.last.arguments['position'], closeTo(30000, 100));
    await tester.tap(find.text('Stop'));
    await tester.pump();
    expect(calls.map((call) => call.method), ['open', 'pause', 'play', 'seek', 'stop']);
    await tester.pumpWidget(const SizedBox());
  }, skip: !Platform.isWindows);
}
