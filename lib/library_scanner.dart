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
  }) async {
    final folder = Directory(folderPath);
    if (!await folder.exists()) {
      throw FileSystemException(
        'The selected folder is not available.',
        folderPath,
      );
    }

    final bookFiles = <({String path, int size, int modified})>[];
    final photos = <LibraryPhoto>[];
    final mediaFiles = <LibraryMediaFile>[];
    final previousBooks = {
      for (final book in previous?.books ?? const <EpubBook>[]) book.path: book,
    };
    final previousMedia = {
      for (final file in previous?.mediaFiles ?? const <LibraryMediaFile>[])
        file.path: file,
    };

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
        bookFiles.add((
          path: entity.path,
          size: stat.size,
          modified: stat.modified.millisecondsSinceEpoch,
        ));
      } else if (PhotoScanner.supports(name)) {
        final stat = await entity.stat();
        photos.add(
          LibraryPhoto(
            path: entity.path,
            name: name,
            size: stat.size,
            modified: stat.modified.millisecondsSinceEpoch,
          ),
        );
      } else {
        final kind = MediaScanner.kindFor(name);
        if (kind == null) continue;
        final stat = await entity.stat();
        final cached = previousMedia[entity.path];
        if (cached != null &&
            cached.sameFile(stat.size, stat.modified.millisecondsSinceEpoch)) {
          mediaFiles.add(cached);
        } else {
          mediaFiles.add(
            LibraryMediaFile(
              path: entity.path,
              name: name,
              kind: kind,
              size: stat.size,
              modified: stat.modified.millisecondsSinceEpoch,
            ),
          );
        }
      }
      onProgress?.call(bookFiles.length + photos.length + mediaFiles.length);
    }

    bookFiles.sort(
      (a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()),
    );
    photos.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    mediaFiles.sort(
      (a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()),
    );

    final books = await mapLimit(bookFiles, 4, (file) async {
      final cached = previousBooks[file.path];
      if (cached != null && cached.sameFile(file.size, file.modified)) {
        return cached;
      }
      return _books.readBook(
        file.path,
        size: file.size,
        modified: file.modified,
      );
    });

    return LibrarySnapshot(
      folderPath: folderPath,
      books: books,
      photos: photos,
      mediaFiles: mediaFiles,
    );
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
