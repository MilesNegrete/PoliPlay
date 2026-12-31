import 'dart:async';

import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';

import 'video_playback.dart';

/// One local player per keyed music banner. The Dart queue handles repeat
/// and track changes, just as it does for the Windows player.
class LinuxMusicPlayer {
  Player? _player;
  String? _path;
  String? _error;
  StreamSubscription<String>? _errors;

  Future<Map<Object?, Object?>> command(
    String name, [
    Map<String, Object>? args,
  ]) async {
    try {
      if (_player == null) {
        MediaKit.ensureInitialized();
        _player = Player();
        _errors = _player!.stream.error.listen((message) => _error = message);
      }
      final player = _player!;
      switch (name) {
        case 'open':
          _path = args!['path'] as String;
          _error = null;
          await configureLocalPlayback(player, _path!);
          await player.setVolume(_volume(args));
          await player.setRate(args['speed'] as double);
          if (_player == null) return {};
          await player.open(
            Media(
              _path!,
              start: Duration(milliseconds: args['offset'] as int? ?? 0),
            ),
            play: args['restore'] != true,
          );
        case 'settings':
          await player.setVolume(_volume(args!));
        case 'play':
          await player.play();
        case 'pause':
          await player.pause();
        case 'stop':
          await player.stop();
        case 'seek':
          await player.seek(Duration(milliseconds: args!['position'] as int));
        case 'speed':
          await player.setRate(args!['speed'] as double);
      }
      final state = player.state;
      return {
        'path': _path,
        'position': state.position.inMilliseconds,
        'duration': state.duration.inMilliseconds,
        'playing': state.playing && !state.completed,
        'ended': state.completed,
        'seekable': state.duration > Duration.zero,
        'loading': state.buffering,
        'error': _error,
      };
    } catch (error) {
      throw PlatformException(code: 'linux_audio', message: error.toString());
    }
  }

  double _volume(Map<String, Object> args) =>
      args['muted'] == true ? 0 : ((args['volume'] as double?) ?? 1.0) * 100;

  Future<void> dispose() async {
    final player = _player;
    _player = null;
    await _errors?.cancel();
    await player?.dispose();
  }
}
