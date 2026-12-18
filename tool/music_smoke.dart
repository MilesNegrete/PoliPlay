// Run with flutter run -d macos -t tool/music_smoke.dart (or -d linux).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/mini_player.dart';
import 'package:poliplay/music_player.dart';

// Four seconds of mono, 16-bit PCM silence at 8 kHz.
Uint8List silence() {
  final data = ByteData(44 + 64000);
  final bytes = data.buffer.asUint8List();
  bytes.setAll(0, 'RIFF'.codeUnits);
  bytes.setAll(8, 'WAVEfmt '.codeUnits);
  bytes.setAll(36, 'data'.codeUnits);
  data
    ..setUint32(4, bytes.length - 8, Endian.little)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, 8000, Endian.little)
    ..setUint32(28, 16000, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(40, 64000, Endian.little);
  return bytes;
}

Future<void> main() async {
  final errors = <String>[];
  final player = MusicPlayer(errors.add);
  final navigator = GlobalKey<NavigatorState>();
  runApp(
    MaterialApp(
      navigatorKey: navigator,
      home: Scaffold(
        body: Center(child: MiniPlayer(player: player)),
      ),
    ),
  );
  final directory = await Directory.systemTemp.createTemp('poliplay-test-');
  Future<void> check(String step, bool Function() ready) async {
    for (var i = 0; i < 100; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      if (errors.isNotEmpty) throw StateError(errors.join(', '));
      if (ready()) {
        debugPrint('PASS $step');
        return;
      }
    }
    throw StateError(
      '$step failed at ${player.title} ${player.position} of ${player.duration}',
    );
  }

  try {
    for (final name in ['1 #test.wav', '2 café.wav', '3.wav']) {
      await File('${directory.path}/$name').writeAsBytes(silence());
    }
    await File('${directory.path}/video.mp4').create();
    final files = await MediaScanner().scan(directory.path);
    await player.open(files[1], files);
    await check(
      'selected track and music filter',
      () =>
          player.title == '2 café.wav' &&
          player.count == 3 &&
          player.position.inMilliseconds > 100,
    );
    await player.toggle();
    await check('pause', () => !player.playing);
    await player.setVolume(35);
    await check('volume', () => player.volume == 35);
    await player.mute();
    await check('mute', () => player.volume == 0);
    await player.mute();
    await check('restore volume', () => player.volume == 35);
    await player.toggle();
    await check('resume', () => player.playing);
    await player.next();
    await check('next', () => player.index == 2);
    await player.previous();
    await check('previous', () => player.index == 1);
    await player.seek(const Duration(seconds: 3));
    await check('seek', () => player.position.inSeconds == 3);
    navigator.currentState!.push(
      MaterialPageRoute<void>(builder: (_) => const Scaffold()),
    );
    await check(
      'auto advance behind another route',
      () => player.index == 2 && player.position.inMilliseconds > 150,
    );
    navigator.currentState!.pop();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await player.stop();
    await check('stop', () => !player.playing && player.title == null);
    debugPrint('Music smoke test complete');
  } finally {
    await directory.delete(recursive: true);
  }
}
