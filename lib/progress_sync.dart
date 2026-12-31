import 'package:galley/galley.dart' as galley;

import 'android_library.dart';
import 'epub_scanner.dart';
import 'media_scanner.dart';
import 'media_serial.dart';
import 'mobi_reader.dart';
import 'reader_state_store.dart';
import 'video_history.dart';

typedef ProgressMap = Map<String, dynamic>;

// Reuse file identities across automatic syncs until a scan observes a change.
class ProgressCache {
  final hashes = <(String, int, int), String>{};
  final readerKeys = <(String, int, int), String>{};
}

class ProgressSync {
  ProgressSync(
    this.books,
    this.videos,
    this.reader,
    this.history,
    this.prefix, {
    ProgressCache? cache,
  }) : cache = cache ?? ProgressCache();
  final ProgressCache cache;
  final List<EpubBook> books;
  final List<LibraryMediaFile> videos;
  final ReaderStateStore reader;
  final VideoHistory history;
  final String Function(LibraryMediaFile) prefix;
  Future<String?> _key(
    String path,
    String category,
    int size,
    int modified,
  ) async {
    final stamp = (path, size, modified);
    final hash = cache.hashes[stamp] ?? await mediaFingerprint(path);
    if (hash == null) return null;
    if (size > 0 && modified > 0) cache.hashes[stamp] = hash;
    return '${mediaSerial(category, hash)}:$hash';
  }

  // Use the same local lookup as each reader, including pre-sync saves.
  Future<String?> _readerKey(EpubBook book) async {
    if (book.format == 'pdf' || book.format == 'cbz') {
      return '${book.format}:${AndroidLibrary.documentKey(book.path)}';
    }
    final stamp = (book.path, book.size, book.modified);
    if (cache.readerKeys.containsKey(stamp)) return cache.readerKeys[stamp];
    try {
      final path = await AndroidLibrary.localFile(book.path);
      final mobi = book.format == 'mobi';
      final cached = mobi ? await cachedMobiEpub(path) : path;
      final info = cached == null
          ? await galley.EpubBook.readInfoFromBytes(await openMobi(path))
          : await galley.EpubBook.readInfo(cached);
      final key = info.contentFingerprint;
      if (key != null && book.size > 0 && book.modified > 0) {
        cache.readerKeys[stamp] = key;
      }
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
      final paged = book.format == 'pdf' || book.format == 'cbz';
      if (!paged && !state.started.containsKey(book.path)) {
        continue;
      }
      final saved = _reading(state.positions[await _readerKey(book)], paged);
      if (saved == null) continue;
      final key = await _key(
        book.path,
        bookPrefix(book.fields['identifier']),
        book.size,
        book.modified,
      );
      if (key != null && saved['progress'] > (result[key]?['progress'] ?? -1)) {
        result[key] = saved;
      }
    }
    for (final video in videos) {
      if (video.kind != MediaKind.video) continue;
      final ms = history.resume(video.path).inMilliseconds;
      if (ms <= 0) continue;
      final key = await _key(
        video.path,
        prefix(video),
        video.size,
        video.modified,
      );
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
      final key = await _key(
        book.path,
        bookPrefix(book.fields['identifier']),
        book.size,
        book.modified,
      );
      final paged = book.format == 'pdf' || book.format == 'cbz';
      final saved = _reading(remote[key], paged);
      if (saved == null) continue;
      final local = await _readerKey(book);
      if (local == null) continue;
      final current = _reading(state.positions[local], paged);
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
      final ms =
          remote[await _key(video.path, category, video.size, video.modified)];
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
