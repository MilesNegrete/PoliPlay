import 'dart:convert';
import 'dart:io';

class VideoHistory {
  final _positions = <String, int>{};
  File? _file;
  Future<void> _writes = Future.value();

  Duration resume(String path) => Duration(milliseconds: _positions[path] ?? 0);
  Iterable<String> get recent => _positions.keys.toList().reversed;

  Future<void> load(File file) async {
    _file = file;
    if (!await file.exists()) return;
    final data = jsonDecode(await file.readAsString());
    if (data is Map) {
      for (final MapEntry(:key, :value) in data.entries) {
        if (key is String && value is int && value > 0) _positions[key] = value;
      }
    }
  }

  Future<void> save(String path, Duration position, {bool flush = true}) {
    _positions.remove(path);
    if (position > Duration.zero) _positions[path] = position.inMilliseconds;
    final file = _file;
    if (file == null) {
      return Future.error(StateError('Video history unavailable'));
    }
    final snapshot = jsonEncode(_positions);
    final write = _writes.then((_) async {
      final temp = File('${file.path}.tmp');
      await temp.writeAsString(snapshot, flush: flush);
      await temp.rename(file.path);
    });
    _writes = write.catchError((Object _) {});
    return write;
  }
}
