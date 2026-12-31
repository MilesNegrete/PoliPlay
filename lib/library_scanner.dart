import 'dart:io';

import 'epub_scanner.dart';
import 'library_store.dart';
import 'media_scanner.dart';
import 'photo_scanner.dart';
import 'work_pool.dart';

class LibraryScanner {
  LibraryScanner({EpubScanner? books}) : _books = books ?? EpubScanner();

  final EpubScanner _books;

  Future<LibrarySnapshot> scanFolder(
    String folderPath, {
    LibrarySnapshot? previous,
    void Function(int found)? onProgress,
    void Function(LibrarySnapshot snapshot)? onBatch,
  }) async {
    final folder = Directory(folderPath);
    if (!await folder.exists()) {
      throw FileSystemException(
        'The selected folder is not available.',
        folderPath,
      );
    }

    final previousBooks = {
      for (final book in previous?.books ?? const <EpubBook>[]) book.path: book,
    };
    final previousMedia = {
      for (final file in previous?.mediaFiles ?? const <LibraryMediaFile>[])
        file.path: file,
    };

    final books = <EpubBook>[];
    final photos = <LibraryPhoto>[];
    final mediaFiles = <LibraryMediaFile>[];
    final pending = <_PendingScanFile>[];

    LibrarySnapshot snapshot() => LibrarySnapshot(
      folderPath: folderPath,
      books: _sorted(books, (book) => book.path),
      photos: _sorted(photos, (photo) => photo.path),
      mediaFiles: _sorted(mediaFiles, (file) => file.path),
    );

    Future<void> flush({required bool last}) async {
      while (pending.length >= libraryScanBatchSize ||
          (last && pending.isNotEmpty)) {
        final count = pending.length < libraryScanBatchSize
            ? pending.length
            : libraryScanBatchSize;
        final batch = pending.sublist(0, count);
        pending.removeRange(0, count);
        await _readBatch(
          batch,
          previousBooks: previousBooks,
          books: books,
          photos: photos,
          mediaFiles: mediaFiles,
        );
        onBatch?.call(snapshot());
      }
    }

    await for (final entity in folder.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      if (isIgnoredLibrarySidecar(entity.path)) continue;
      final name = entity.path.split(Platform.pathSeparator).last;
      final format = EpubScanner.formatOf(entity.path);
      if (format != null) {
        final stat = await entity.stat();
        pending.add(
          _PendingScanFile.book((
            path: entity.path,
            size: stat.size,
            modified: stat.modified.millisecondsSinceEpoch,
          )),
        );
      } else if (PhotoScanner.supports(name)) {
        final stat = await entity.stat();
        pending.add(
          _PendingScanFile.photo(
            LibraryPhoto(
              path: entity.path,
              name: name,
              size: stat.size,
              modified: stat.modified.millisecondsSinceEpoch,
            ),
          ),
        );
      } else {
        final kind = MediaScanner.kindFor(name);
        if (kind == null) continue;
        final stat = await entity.stat();
        final cached = previousMedia[entity.path];
        pending.add(
          _PendingScanFile.media(
            cached != null &&
                    cached.sameFile(
                      stat.size,
                      stat.modified.millisecondsSinceEpoch,
                    )
                ? cached
                : LibraryMediaFile(
                    path: entity.path,
                    name: name,
                    kind: kind,
                    size: stat.size,
                    modified: stat.modified.millisecondsSinceEpoch,
                  ),
          ),
        );
      }
      onProgress?.call(
        books.length + photos.length + mediaFiles.length + pending.length,
      );
      await flush(last: false);
    }

    await flush(last: true);
    return snapshot();
  }

  Future<void> _readBatch(
    List<_PendingScanFile> batch, {
    required Map<String, EpubBook> previousBooks,
    required List<EpubBook> books,
    required List<LibraryPhoto> photos,
    required List<LibraryMediaFile> mediaFiles,
  }) async {
    final scannedBooks = await mapLimit(
      [
        for (final file in batch)
          if (file.book != null) file.book!,
      ],
      libraryScanBatchSize,
      (file) async {
        final cached = previousBooks[file.path];
        if (cached != null && cached.sameFile(file.size, file.modified)) {
          return cached;
        }
        return _books.readBook(
          file.path,
          size: file.size,
          modified: file.modified,
        );
      },
    );
    var bookIndex = 0;
    for (final file in batch) {
      if (file.book != null) {
        books.add(scannedBooks[bookIndex++]);
      } else if (file.photo != null) {
        photos.add(file.photo!);
      } else if (file.media != null) {
        mediaFiles.add(file.media!);
      }
    }
  }

  Future<List<EpubBook>> countWords(
    List<EpubBook> books, {
    void Function(EpubBook book)? onBook,
  }) {
    return mapLimit(books, 2, (book) async {
      if (book.format != 'epub' || book.wordCount > 0) return book;
      final local = book.path;
      final words = await _books.countWords(local);
      final counted = words > 0 ? book.copyWith(wordCount: words) : book;
      onBook?.call(counted);
      return counted;
    });
  }
}

List<T> _sorted<T>(List<T> items, String Function(T item) path) =>
    [...items]
      ..sort((a, b) => path(a).toLowerCase().compareTo(path(b).toLowerCase()));

class _PendingScanFile {
  const _PendingScanFile.book(this.book) : photo = null, media = null;

  const _PendingScanFile.photo(this.photo) : book = null, media = null;

  const _PendingScanFile.media(this.media) : book = null, photo = null;

  final ({String path, int size, int modified})? book;
  final LibraryPhoto? photo;
  final LibraryMediaFile? media;
}
