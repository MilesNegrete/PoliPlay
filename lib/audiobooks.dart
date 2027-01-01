import 'eink.dart';
import 'diagnostics.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'android_library.dart';
import 'linux_music_player.dart';
import 'm4b.dart';
import 'book_match.dart';
import 'media_scanner.dart';
import 'music_queue.dart';

String _id(LibraryMediaFile f) => AndroidLibrary.documentKey(f.path);
String _folder(LibraryMediaFile f) {
  if (f.folder != null) return f.folder!;
  final path = f.path.startsWith('content://')
      ? Uri.parse(f.path).pathSegments.last
      : f.path;
  final parts = path.replaceAll('\\', '/').split('/');
  return parts.take(parts.length - 1).join('/');
}

bool _m4b(LibraryMediaFile f) => f.name.toLowerCase().endsWith('.m4b');

class AudioBook {
  AudioBook(this.id, this.title, this.files);
  final String id, title;
  final List<LibraryMediaFile> files;
}

class AudioShelf {
  final links = BookLinks();
  final _choices = <String, bool>{};
  final _orders = <String, List<String>>{};
  final _positions = <String, Map<String, dynamic>>{};
  double speed = 1;
  int back = 15, forward = 30;
  File? _file;
  Future<void> saved = Future.value();

  bool contains(LibraryMediaFile f) =>
      f.kind != MediaKind.video &&
      (_choices[_id(f)] ??
          (f.kind == MediaKind.audiobook ||
              _m4b(f) ||
              RegExp(
                r'(^|[/:])audio[ _-]?books?(/|$)',
                caseSensitive: false,
              ).hasMatch(_folder(f))));
  void classify(LibraryMediaFile f, bool book) {
    _choices[_id(f)] = book;
    save();
  }

  List<AudioBook> books(List<LibraryMediaFile> files) {
    final groups = <String, List<LibraryMediaFile>>{};
    for (final f in files.where(contains)) {
      final folder = _folder(f);
      final key = _m4b(f) || folder.isEmpty
          ? _id(f)
          : 'folder:${Uri.tryParse(f.path)?.authority ?? ''}:$folder';
      (groups[key] ??= []).add(f);
    }
    return [for (final e in groups.entries) _book(e.key, e.value)]
      ..sort((a, b) => compareNatural(a.title, b.title));
  }

  AudioBook _book(String id, List<LibraryMediaFile> files) {
    final order = _orders[id] ?? [];
    final rank = {for (int i = 0; i < order.length; i++) order[i]: i};
    files.sort((a, b) {
      final custom = (rank[_id(a)] ?? order.length).compareTo(
        rank[_id(b)] ?? order.length,
      );
      if (custom != 0) return custom;
      if (a.number != b.number) return a.number.compareTo(b.number);
      return compareNatural(a.name, b.name);
    });
    final first = files.first;
    return AudioBook(
      id,
      files.length == 1 ? first.displayName : _folder(first).split('/').last,
      files,
    );
  }

  void move(AudioBook book, int from, int to) {
    book.files.insert(to, book.files.removeAt(from));
    _orders[book.id] = book.files.map(_id).toList();
    save();
  }

  ({int index, int offset}) resume(AudioBook book) {
    final mark = _positions[book.id];
    final index = book.files.indexWhere((f) => _id(f) == mark?['file']);
    return index < 0
        ? (index: 0, offset: 0)
        : (index: index, offset: mark!['offset'] as int);
  }

  void finish(AudioBook book) {
    if (_positions.remove(book.id) != null) save();
  }

  void remember(AudioBook book, int index, int offset) {
    _positions[book.id] = {'file': _id(book.files[index]), 'offset': offset};
    save();
  }

  Future<void> restore(File file) async {
    _file = file;
    if (!await file.exists()) return;
    try {
      final data = jsonDecode(await file.readAsString());
      _choices.addAll(Map<String, bool>.from(data['choices']));
      for (final e in (data['orders'] as Map).entries) {
        _orders[e.key] = List<String>.from(e.value);
      }
      _positions.addAll(
        Map<String, Map<String, dynamic>>.from(data['positions']),
      );
      speed = (data['speed'] as num).toDouble().clamp(.5, 3);
      back = data['back'] as int;
      forward = data['forward'] as int;
      links.restore(data['links'] ?? {});
    } catch (e) {
      debugPrint('Could not restore audiobooks: $e');
    }
  }

  void save() {
    final file = _file;
    if (file == null) return;
    saved = saved
        .then((_) async {
          final tmp = File('${file.path}.tmp');
          await tmp.writeAsString(
            jsonEncode({
              'choices': _choices,
              'links': links.toJson(),
              'orders': _orders,
              'positions': _positions,
              'speed': speed,
              'back': back,
              'forward': forward,
            }),
            flush: true,
          );
          await tmp.rename(file.path);
        })
        .catchError((Object e) {
          debugPrint('Could not save audiobooks: $e');
        });
  }
}

class BookPlayer extends ChangeNotifier {
  BookPlayer(this.shelf, this.queue, {MethodChannel? channel})
    : channel = channel ?? (Platform.isLinux ? null : playbackChannel);
  final AudioShelf shelf;
  final MusicQueue? queue;
  final MethodChannel? channel;
  LinuxMusicPlayer? _linux;
  AudioBook? book;
  int index = 0, position = 0;
  List<int> durations = [];
  List<List<Chapter>> markers = [];
  bool playing = false, busy = false;
  String? error;
  Timer? _poll, _sleep;
  int? _sleepMinutes;
  DateTime? deadline;
  int _generation = 0;
  int _lastSave = 0;
  bool _pauseRequested = false;
  int get total =>
      durations.contains(0) ? 0 : durations.fold(0, (a, b) => a + b);
  int get elapsed => durations.take(index).fold<int>(position, (a, b) => a + b);
  int get remaining =>
      ((total - elapsed) / shelf.speed).round().clamp(0, total * 2);
  List<Chapter> get chapters => markers[index];
  int get chapter => chapters.lastIndexWhere((c) => c.start <= position);
  int get chapterEnd => chapter + 1 < chapters.length
      ? chapters[chapter + 1].start
      : durations[index];

  Future<void> start(AudioBook value) async {
    close();
    final token = ++_generation;
    book = value;
    _pauseRequested = false;
    queue?.suspendForBook(this);
    if (channel == null) _linux = LinuxMusicPlayer();
    channel?.setMethodCallHandler(_event);
    final mark = shelf.resume(value);
    index = mark.index;
    position = mark.offset;
    durations = List.filled(value.files.length, 0);
    markers = [
      for (final f in value.files) [(start: 0, title: f.displayName)],
    ];
    busy = true;
    error = null;
    notifyListeners();
    if (channel != null && queue?.current != null) {
      await _send('pause').catchError((Object _) => null);
      if (token != _generation) return;
    }
    for (int i = 0; i < value.files.length; i++) {
      final f = value.files[i];
      // Linux reports duration through player state once each part opens.
      if (channel != null) {
        try {
          final duration = Platform.isAndroid
              ? await const MethodChannel('poliplay/android_library')
                    .invokeMethod<int>('duration', {'uri': f.path})
              : (await channel!.invokeMapMethod<String, dynamic>('tags', {
                      'path': f.path,
                    }))?['duration']
                    as int?;
          if (token != _generation) return;
          if (duration != null && duration > 0) durations[i] = duration;
        } catch (e) {
          debugPrint('Duration unavailable: $e');
        }
      }
      if (token != _generation) return;
      try {
        if (_m4b(f)) {
          final list = await readM4b(f.path);
          if (token != _generation) return;
          final valid = <Chapter>[];
          for (final c in list) {
            if (c.start < 0 ||
                (durations[i] > 0 && c.start >= durations[i]) ||
                (valid.isNotEmpty && c.start <= valid.last.start)) {
              continue;
            }
            valid.add((
              start: c.start,
              title: c.title.isEmpty ? 'Chapter ${valid.length + 1}' : c.title,
            ));
          }
          if (valid.isNotEmpty) {
            markers[i] = [
              if (valid.first.start > 0) markers[i].first,
              ...valid,
            ];
          }
        }
      } catch (e) {
        debugPrint('Audio metadata unavailable: $e');
      }
      if (token != _generation) return;
    }
    await _open(index, position, true);
  }

  Future<void> _event(MethodCall call) async {
    switch (call.method) {
      case 'refresh':
        await refresh();
      case 'next':
        await navigate(1);
      case 'previous':
        await navigate(-1);
      case 'pause':
      case 'interrupt':
        await command('pause');
      case 'play':
        await command('play');
    }
  }

  Future<Map?> _send(String method, [Map<String, Object>? args]) =>
      _linux?.command(method, args) ??
      channel!.invokeMapMethod<Object?, Object?>(method, args);
  Future<void> _open(int part, int offset, bool play) async {
    final token = ++_generation;
    index = part;
    position = offset;
    busy = true;
    playing = false;
    _poll?.cancel();
    notifyListeners();
    final f = book!.files[index];
    try {
      var state = await _send('open', {
        'path': f.path,
        'title': book!.title,
        'restore': true,
        if (_linux != null) 'offset': offset,
        'volume': queue?.volume ?? 1.0,
        'loop': false,
        'muted': queue?.muted ?? false,
        'speed': shelf.speed,
      });
      for (
        int retries = 0;
        token == _generation && state?['loading'] == true && retries < 150;
        retries++
      ) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        if (token != _generation) return;
        state = await _send('state');
      }
      if (token != _generation) return;
      if (state?['error'] != null || state?['loading'] == true) {
        throw StateError(state?['error'] ?? 'Loading timed out');
      }
      _duration(state);
      if (durations[index] > 0) {
        position = position.clamp(0, durations[index] - 1);
      }
      await _send('speed', {'speed': shelf.speed});
      if (token != _generation) return;
      await _send('seek', {'position': position});
      if (token != _generation) return;
      if (play && !_pauseRequested) await _send('play');
      if (token != _generation) return;
      if (_pauseRequested) await _send('pause');
      if (token != _generation) return;
      busy = false;
      playing = play && !_pauseRequested;
      _save();
      _poll = Timer.periodic(const Duration(milliseconds: 750), (_) {
        if (playing || deadline != null) refresh();
      });
      notifyListeners();
    } catch (e) {
      if (token == _generation) _fail(e);
    }
  }

  void _duration(Map? state) {
    final d = state?['duration'];
    if (d is int && d > 0) durations[index] = d;
  }

  void _save() {
    if (book == null || busy || error != null) return;
    if (index == durations.length - 1 &&
        durations[index] > 0 &&
        position >= durations[index]) {
      shelf.finish(book!);
    } else {
      shelf.remember(book!, index, position);
    }
    _lastSave = position;
  }

  void _fail(Object e) {
    diagnosticLog.record(DiagnosticEvent.audiobook);
    error = e.toString();
    busy = playing = false;
    _poll?.cancel();
    notifyListeners();
  }

  Future<void> refresh() => command('state');
  int _request = 0;
  Future<void> command(String name, [Map<String, Object>? args]) async {
    if (name == 'pause') _pauseRequested = true;
    if (name == 'play') _pauseRequested = false;
    if (book == null || busy || error != null) return;
    final token = _generation, request = ++_request;
    try {
      final state = await _send(name, args);
      if (token != _generation ||
          request != _request ||
          state?['path'] != book!.files[index].path) {
        return;
      }
      if (state?['error'] != null) throw StateError(state!['error']);
      _duration(state);
      final previousChapter = chapter;
      final previousPosition = position;
      final wasPlaying = playing;
      playing = state?['playing'] == true;
      position = name == 'seek'
          ? args!['position'] as int
          : state?['position'] as int? ?? position;
      if (playing) _pauseRequested = false;
      if (state?['ended'] == true && name != 'seek') {
        if (index + 1 < durations.length) {
          await _open(index + 1, 0, true);
          return;
        }
        position = durations[index];
        playing = false;
        if (deadline != null) cancelSleep();
      }
      if (name == 'state' &&
          wasPlaying == playing &&
          previousPosition == position &&
          deadline == null) {
        return;
      }
      if (!playing || name != 'state' || (position - _lastSave).abs() >= 5000) {
        if (_lastSave != position || name != 'state') _save();
      }
      final remaining = deadline?.difference(DateTime.now()).inMilliseconds;
      final minutes = remaining == null ? null : (remaining / 60000).ceil();
      final sameMinute = minutes == _sleepMinutes;
      _sleepMinutes = minutes;
      if (name == 'state' &&
          wasPlaying == playing &&
          previousChapter == chapter &&
          display.defer(previousPosition, position) &&
          sameMinute) {
        return;
      }
      notifyListeners();
    } catch (e) {
      if (token == _generation) _fail(e);
    }
  }

  Future<void> seek(int part, int offset) async {
    if (busy || book == null) return;
    if (part != index) return _open(part, offset, playing);
    await command('seek', {'position': offset});
  }

  Future<void> skip(int delta) async {
    int part = index, target = position + delta;
    while (target < 0 && part > 0 && durations[part - 1] > 0) {
      target += durations[--part];
    }
    while (part + 1 < durations.length &&
        durations[part] > 0 &&
        target >= durations[part]) {
      target -= durations[part++];
    }
    await seek(part, target.clamp(0, durations[part]));
  }

  Future<void> navigate(int direction) async {
    if (book == null || busy) return;
    final n = chapter + direction;
    if (n >= 0 && n < chapters.length) return seek(index, chapters[n].start);
    if (n < 0 && index > 0) {
      return seek(index - 1, markers[index - 1].last.start);
    }
    if (n >= chapters.length && index + 1 < markers.length) {
      return seek(index + 1, 0);
    }
    if (n < 0) return seek(0, 0);
  }

  Future<void> startFromBeginning() {
    _pauseRequested = false;
    return _open(0, 0, true);
  }

  void configureSkip(bool backward, int seconds) {
    if (backward) {
      shelf.back = seconds;
    } else {
      shelf.forward = seconds;
    }
    shelf.save();
    notifyListeners();
  }

  void sleep(Duration duration) {
    cancelSleep();
    deadline = DateTime.now().add(duration);
    _sleep = Timer(duration, () {
      cancelSleep();
      command('pause');
    });
    notifyListeners();
  }

  void cancelSleep() {
    deadline = null;
    _sleep?.cancel();
    notifyListeners();
  }

  void close() {
    if (book == null) return;
    _save();
    _generation++;
    _poll?.cancel();
    _sleep?.cancel();
    deadline = null;
    if (_linux != null) {
      unawaited(_linux!.dispose());
      _linux = null;
    } else {
      channel!.setMethodCallHandler(null);
      unawaited(_send('stop').catchError((Object _) => null));
    }
    book = null;
    playing = busy = false;
    notifyListeners();
  }

  @override
  void dispose() {
    close();
    super.dispose();
  }
}
