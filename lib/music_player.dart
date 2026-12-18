import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:media_kit/media_kit.dart';

import 'media_scanner.dart';

/// The library owns this session, so pushing a reader or photo route keeps
/// audio alive. Only the visible seek bar subscribes to position changes.
class MusicPlayer extends ChangeNotifier {
  MusicPlayer(this.onError);

  final ValueChanged<String> onError;
  Player? _player;
  final _subscriptions = <StreamSubscription<dynamic>>[];
  bool _disposed = false;
  double _audibleVolume = 100;

  PlayerState? get _state => _player?.state;
  int get index => _state?.playlist.index ?? 0;
  int get count => _state?.playlist.medias.length ?? 0;
  bool get playing => _state?.playing ?? false;
  double get volume => _state?.volume ?? 100;
  Duration get position => _state?.position ?? Duration.zero;
  Duration get duration => _state?.duration ?? Duration.zero;
  Stream<Duration>? get positions => _player?.stream.position;

  String? get title {
    if (index < 0 || index >= count) return null;
    final media = _state!.playlist.medias[index];
    return media.extras?['name'] as String? ?? media.uri.split('/').last;
  }

  Player _createPlayer() {
    MediaKit.ensureInitialized();
    final player = Player();
    final events = player.stream;
    _subscriptions.addAll([
      events.playlist.listen((_) => notifyListeners()),
      events.playing.listen((_) => notifyListeners()),
      events.duration.listen((_) => notifyListeners()),
      events.volume.listen((_) => notifyListeners()),
      events.error.listen((message) {
        debugPrint('Audio playback error: $message');
        onError('Could not play audio. Check the file and its format.');
      }),
    ]);
    return player;
  }

  Future<void> _run(Future<void> Function(Player) command) async {
    if (_disposed) return;
    try {
      await command(_player ??= _createPlayer());
    } catch (error) {
      debugPrint('Music player: $error');
      if (!_disposed) {
        onError(
          'Playback unavailable. Check the audio file and player installation.',
        );
      }
    }
  }

  Future<void> open(
    LibraryMediaFile selected,
    List<LibraryMediaFile> library,
  ) async {
    if (selected.kind != MediaKind.music) return;
    if (!await File(selected.path).exists()) {
      if (!_disposed) {
        onError('Cannot access ${selected.name}. Rescan its folder.');
      }
      return;
    }
    final songs = library
        .where((file) => file.kind == MediaKind.music)
        .toList();
    var start = songs.indexWhere((song) => song.path == selected.path);
    if (start < 0) {
      // Continue can point to a track outside the current library.
      songs
        ..clear()
        ..add(selected);
      start = 0;
    }
    await _run(
      (player) => player.open(
        Playlist([
          for (final song in songs)
            Media(Uri.file(song.path).toString(), extras: {'name': song.name}),
        ], index: start),
      ),
    );
  }

  Future<void> toggle() => _run((player) => player.playOrPause());
  Future<void> previous() => _run((player) => player.previous());
  Future<void> next() => _run((player) => player.next());
  Future<void> stop() => _run((player) => player.stop());
  Future<void> seek(Duration value) => _run((player) => player.seek(value));
  Future<void> setVolume(double value) {
    if (value > 0) _audibleVolume = value;
    return _run((player) => player.setVolume(value));
  }

  Future<void> mute() => setVolume(volume > 0 ? 0 : _audibleVolume);

  @override
  void dispose() {
    _disposed = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    unawaited(_player?.dispose());
    super.dispose();
  }
}
