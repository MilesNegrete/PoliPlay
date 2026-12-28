import 'package:galley/galley.dart' as galley;

import 'android_library.dart';
import 'epub_scanner.dart';
import 'media_scanner.dart';
import 'media_serial.dart';
import 'mobi_reader.dart';
import 'reader_state_store.dart';
import 'video_history.dart';

typedef ProgressMap = Map<String, dynamic>;

class ProgressSync {
  ProgressSync(this.books, this.videos, this.reader, this.history, this.prefix);
  final List<EpubBook> books;
  final List<LibraryMediaFile> videos;
  final ReaderStateStore reader;
  final VideoHistory history;
  final String Function(LibraryMediaFile) prefix;
  final _keys = <String, String>{};
  final _readerKeys = <String, String>{};

  Future<String?> _key(String path, String category) async {
    if (_keys.containsKey(path)) return _keys[path];
    final hash = await mediaFingerprint(path);
    if (hash == null) return null;
    return _keys[path] = '${mediaSerial(category, hash)}:$hash';
  }

  // Use the same local lookup as each reader, including pre-sync saves.
  Future<String?> _readerKey(EpubBook book) async {
    if (book.format == 'pdf') {
      return 'pdf:${AndroidLibrary.documentKey(book.path)}';
    }
    if (_readerKeys.containsKey(book.path)) return _readerKeys[book.path];
    try {
      final path = await AndroidLibrary.localFile(book.path);
      final mobi = book.format == 'mobi';
      final cached = mobi ? await cachedMobiEpub(path) : path;
      final info = cached == null
          ? await galley.EpubBook.readInfoFromBytes(await openMobi(path))
          : await galley.EpubBook.readInfo(cached);
      final key = info.contentFingerprint;
      if (key != null) _readerKeys[book.path] = key;
      return key;
    } on Exception {
      return null;
    }
  }

  // Whitelist numeric fields only. Never serialize reader state or local paths.
  ProgressMap? _reading(Object? record, bool pdf) {
    if (record is! Map) return null;
    final fraction = record['progress'];
    final pos = record['position'];
    if (fraction is! num ||
        !fraction.isFinite ||
        fraction < 0 ||
        fraction > 1 ||
        pos is! Map) {
      return null;
    }
    final fields = pdf ? ['page'] : ['spine', 'node', 'offset'];
    for (final field in fields) {
      final n = pos[field];
      if (n is! int || n < (pdf ? 1 : 0) || n > 100000000) return null;
    }
    return {
      'progress': fraction.toDouble(),
      'position': {
        if (!pdf) 'v': 1,
        for (final field in fields) field: pos[field],
      },
    };
  }

  Future<ProgressMap> snapshot() async {
    final state = await reader.load();
    final result = <String, dynamic>{};
    for (final book in books) {
      if (book.format != 'pdf' && !state.started.containsKey(book.path)) {
        continue;
      }
      final saved = _reading(
        state.positions[await _readerKey(book)],
        book.format == 'pdf',
      );
      if (saved == null) continue;
      final key = await _key(book.path, bookPrefix(book.fields['identifier']));
      if (key != null && saved['progress'] > (result[key]?['progress'] ?? -1)) {
        result[key] = saved;
      }
    }
    for (final video in videos) {
      if (video.kind != MediaKind.video) continue;
      final ms = history.resume(video.path).inMilliseconds;
      if (ms <= 0) continue;
      final key = await _key(video.path, prefix(video));
      if (key != null && ms > (result[key] ?? 0)) result[key] = ms;
    }
    return result;
  }

  Future<int> merge(ProgressMap remote, {bool Function()? cancelled}) async {
    var count = 0;
    if (remote.isEmpty) return count;
    final categories = remote.keys
        .where((key) => key.isNotEmpty)
        .map((key) => key[0])
        .toSet();
    final state = await reader.load();
    for (final book in books) {
      if (!categories.contains('B') || cancelled?.call() == true) break;
      final key = await _key(book.path, bookPrefix(book.fields['identifier']));
      final saved = _reading(remote[key], book.format == 'pdf');
      if (saved == null) continue;
      final local = await _readerKey(book);
      if (local == null) continue;
      final current = _reading(state.positions[local], book.format == 'pdf');
      if (current != null && current['progress'] >= saved['progress']) continue;
      if (cancelled?.call() == true) return count;
      await reader.savePosition(
        local,
        saved['position'],
        progress: saved['progress'],
        path: book.path,
      );
      count++;
    }
    for (final video in videos) {
      if (video.kind != MediaKind.video) continue;
      if (cancelled?.call() == true) return count;
      final category = prefix(video);
      if (!categories.contains(category)) continue;
      final ms = remote[await _key(video.path, category)];
      if (ms is! int ||
          ms > const Duration(days: 30).inMilliseconds ||
          ms <= history.resume(video.path).inMilliseconds) {
        continue;
      }
      await history.save(video.path, Duration(milliseconds: ms));
      count++;
    }
    return count;
  }
}
