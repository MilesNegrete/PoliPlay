import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'audiobooks.dart';
import 'linked_quote.dart';
import 'media_link.dart';
import 'media_scanner.dart';
import 'video_history.dart';

enum MusicRepeatMode { off, all, one }

class MusicQueue extends ChangeNotifier {
  Map<String, LibraryMediaFile> _library = {};
  List<LibraryMediaFile> _songs = [];
  List<LibraryMediaFile> _order = [];
  final _playlists = <String, List<String>>{};
  LibraryMediaFile? _current;
  int _index = -1;
  double _speed = 1;
  double get speed => _speed;
  set speed(double value) {
    _speed = value;
    _changed();
  }

  bool fullScreen = false;
  void toggleFullScreen() {
    fullScreen = !fullScreen;
    notifyListeners();
  }

  bool _shuffle = false;
  MusicRepeatMode _repeat = MusicRepeatMode.off;
  double _volume = 1;
  bool _muted = false;
  bool _collapsed = false;
  bool _reading = false;
  BookPlayer? _bookPlayer;
  BookPlayer? get bookPlayer => _bookPlayer;
  bool get suspended => _bookPlayer != null;

  void suspendForBook(BookPlayer player) {
    fullScreen = false;
    startOffset = null;
    _bookPlayer = player;
    _collapsed = false;
    _restorePaused = true;
    notifyListeners();
  }

  void resumeMusic() {
    fullScreen = false;
    _bookPlayer = null;
    notifyListeners();
  }

  bool _restorePaused = false;
  int _playRequest = 0;
  int get playRequest => _playRequest;
  int _revision = 0;
  File? _file;
  Future<void> _writes = Future.value();

  double get volume => _volume;
  bool get muted => _muted;
  bool get collapsed => _collapsed;
  bool get reading => _reading;
  bool get restorePaused => _restorePaused;
  List<LibraryMediaFile> get order => List.unmodifiable(_order);
  List<String> get playlists => _playlists.keys.toList()..sort();
  List<LibraryMediaFile> playlist(String name) =>
      _resolve(_playlists[name] ?? []);
  List<LibraryMediaFile> _resolve(Iterable<String> paths) =>
      paths.map((p) => _library[p]).nonNulls.toList();

  void setReading(bool value) {
    _reading = value;
    notifyListeners();
  }

  void toggleCollapsed() {
    _collapsed = !_collapsed;
    _changed();
  }

  void setVolume(double value) {
    _volume = value.clamp(0.0, 1.0);
    _muted = false;
    _changed();
  }

  void toggleMute() {
    _muted = !_muted;
    _changed();
  }

  LibraryMediaFile? get current => _current;
  bool get shuffle => _shuffle;
  MusicRepeatMode get repeat => _repeat;
  bool get _wrap => _repeat == MusicRepeatMode.all && _order.length > 1;
  bool get hasPrevious => _index >= 0 && (_index > 0 || _wrap);
  bool get hasNext => _index >= 0 && (_index + 1 < _order.length || _wrap);
  bool get replayOnEnd =>
      _repeat == MusicRepeatMode.one ||
      (_repeat == MusicRepeatMode.all && _order.length == 1 && _index == 0);

  void setLibrary(List<LibraryMediaFile> library) {
    _library = {
      for (final file in library)
        if (file.kind == MediaKind.music) file.path: file,
    };
    if (_current == null) {
      _songs = _library.values.toList();
      _order = [..._songs];
    } else if (_current!.kind != MediaKind.video) {
      _songs = _resolve(_songs.map((s) => s.path));
      _order = _resolve(_order.map((s) => s.path));
      _current = _library[_current!.path] ?? _current;
      _index = _order.indexWhere((s) => s.path == _current!.path);
    }
    notifyListeners();
  }

  VideoHistory? videoHistory;
  VoidCallback? showVideo;
  Future<void> Function(MediaLink)? openMediaLink;
  Future<void> Function(LinkedQuote)? openQuote;
  int? startOffset;
  void select(
    LibraryMediaFile song, {
    List<LibraryMediaFile>? from,
    int? offset,
  }) {
    if (song.kind != MediaKind.video) {
      videoHistory = null;
      showVideo = null;
    }
    startOffset = offset;
    _bookPlayer = null;
    _restorePaused = false;
    _playRequest++;
    _current = _library[song.path] ?? song;
    _songs = from?.toList() ?? _library.values.toList();
    _reorder();
    _changed();
  }

  void _reorder() {
    _order = [..._songs];
    _index = _songs.indexWhere((song) => song.path == _current?.path);
    if (_shuffle && _index >= 0) {
      _order.removeAt(_index);
      _order.shuffle();
      _order.insert(0, _current!);
      _index = 0;
    }
  }

  void toggleShuffle() {
    _shuffle = !_shuffle;
    _reorder();
    _changed();
  }

  void cycleRepeat() {
    _repeat = MusicRepeatMode
        .values[(_repeat.index + 1) % MusicRepeatMode.values.length];
    _changed();
  }

  bool followPlayback(String? path) {
    final index = _order.indexWhere((f) => f.path == path);
    if (index < 0 || index == _index) return false;
    startOffset = null;
    _index = index;
    _current = _order[index];
    _restorePaused = true;
    _changed();
    return true;
  }

  void previous() {
    if (hasPrevious) jump((_index - 1) % _order.length);
  }

  void next() {
    if (hasNext) jump((_index + 1) % _order.length);
  }

  void jump(int index) {
    startOffset = null;
    _bookPlayer = null;
    _restorePaused = false;
    _playRequest++;
    _index = index;
    _current = _order[index];
    _changed();
  }

  void playNext(LibraryMediaFile song) {
    if (_current == null) {
      select(song, from: [song]);
      return;
    }
    if (_current!.path == song.path) return;
    for (final list in [_order, _songs]) {
      list.removeWhere((s) => s.path == song.path);
      list.insert(list.indexWhere((s) => s.path == _current!.path) + 1, song);
    }
    _index = _order.indexWhere((s) => s.path == _current!.path);
    _changed();
  }

  void removeFromQueue(LibraryMediaFile song) {
    if (song.path == _current?.path) return;
    _order.removeWhere((s) => s.path == song.path);
    _songs.removeWhere((s) => s.path == song.path);
    _index = _order.indexWhere((s) => s.path == _current?.path);
    _changed();
  }

  void addToPlaylist(String name, LibraryMediaFile song) =>
      addTracks(name, [song]);

  void addTracks(String name, List<LibraryMediaFile> tracks) {
    _playlists[name] = {
      ...?_playlists[name],
      for (final song in tracks) song.path,
    }.toList();
    _changed();
  }

  void removeFromPlaylist(String name, LibraryMediaFile song) {
    _playlists[name]?.remove(song.path);
    _changed();
  }

  void deletePlaylist(String name) {
    _playlists.remove(name);
    _changed();
  }

  void stop() {
    fullScreen = false;
    _current = null;
    videoHistory = null;
    showVideo = null;
    _index = -1;
    _bookPlayer = null;
    _restorePaused = false;
    _changed();
  }

  // Persist both the original and shuffled order so Previous and unshuffle
  // still work after restarting. Never start playing on application launch.
  Future<void> restore(File file) async {
    _file = file;
    if (!await file.exists()) return;
    final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    if (data['version'] != 1) {
      throw const FormatException('Unknown music queue version');
    }
    for (final entry in (data['playlists'] as Map).entries) {
      _playlists[entry.key as String] = List<String>.from(entry.value as List);
    }
    _shuffle = data['shuffle'] == true;
    _repeat = MusicRepeatMode.values.byName(data['repeat'] as String);
    _collapsed = data['collapsed'] == true;
    _speed = (data['speed'] as num?)?.toDouble().clamp(.5, 2.0) ?? 1;
    _volume = (data['volume'] as num).toDouble().clamp(0.0, 1.0);
    _muted = data['muted'] == true;
    _songs = _resolve(List<String>.from(data['songs'] as List));
    _order = _resolve(List<String>.from(data['order'] as List));
    _index = _order.indexWhere((s) => s.path == data['current']);
    if (_index >= 0) {
      _current = _order[_index];
      _restorePaused = true;
    }
    notifyListeners();
  }

  Future<void> get saved => _writes;

  void _changed() {
    notifyListeners();
    final file = _file;
    if (file == null) return;
    final revision = ++_revision;
    _writes = _writes
        .then((_) async {
          // Coalesce changes while the previous snapshot is being flushed.
          if (revision != _revision) return;
          final json = jsonEncode({
            'version': 1,
            'songs': _songs.map((s) => s.path).toList(),
            'order': _order.map((s) => s.path).toList(),
            'current': _current?.path,
            'playlists': _playlists,
            'shuffle': shuffle,
            'repeat': repeat.name,
            'collapsed': collapsed,
            'volume': volume,
            'speed': speed,
            'muted': muted,
          });
          final temp = File('${file.path}.tmp');
          await temp.writeAsString(json, flush: true);
          await temp.rename(file.path);
        })
        .catchError((Object error) {
          debugPrint('Could not save music: $error');
        });
  }
}
