import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/mini_player.dart';
import 'package:poliplay/music_player.dart';

class _TestPlayer extends MusicPlayer {
  _TestPlayer() : super(fail);

  final clock = StreamController<Duration>.broadcast();
  @override
  Stream<Duration> get positions => clock.stream;
  @override
  String? get title => 'A long track name ' * 10;
  @override
  int get count => 2;
  @override
  Duration get duration => const Duration(minutes: 3, seconds: 20);
  @override
  bool playing = true;
  @override
  Future<void> toggle() async {
    playing = !playing;
    notifyListeners();
  }
}

void main() {
  for (final width in [320.0, 800.0]) {
    testWidgets('Mini-player controls and progress at width $width', (
      tester,
    ) async {
      final player = _TestPlayer();
      addTearDown(player.dispose);
      addTearDown(player.clock.close);

      Widget screen(bool visible) => MaterialApp(
        home: Scaffold(
          body: TickerMode(
            enabled: visible,
            child: SizedBox(
              width: width,
              child: MiniPlayer(player: player),
            ),
          ),
        ),
      );
      await tester.pumpWidget(screen(true));
      expect(find.text('Track 1 of 2'), findsOneWidget);
      expect(find.text('3:20'), findsOneWidget);
      expect(player.clock.hasListener, isTrue);
      await tester.tap(find.byTooltip('Pause'));
      await tester.pump();
      expect(find.byTooltip('Play'), findsOneWidget);
      await tester.pumpWidget(screen(false));
      expect(player.clock.hasListener, isFalse);
      await tester.pumpWidget(screen(true));
      expect(player.clock.hasListener, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
