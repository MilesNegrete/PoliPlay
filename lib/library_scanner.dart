import 'epub_scanner.dart';
import 'library_store.dart';
import 'media_scanner.dart';
import 'photo_scanner.dart';
import 'work_pool.dart';

class LibraryScanner {
  LibraryScanner({required this.books});
  final EpubScanner books;
  Future<LibrarySnapshot> scanFolder(
    String path, {
    LibrarySnapshot? previous,
    required void Function(int) onProgress,
  }) async {
    final found = await books.scan(
      path,
      previous: {for (final b in previous?.books ?? <EpubBook>[]) b.path: b},
    );
    onProgress(found.length);
    final photos = await PhotoScanner().scan(path);
    onProgress(found.length + photos.length);
    final media = await MediaScanner().scan(path);
    onProgress(found.length + photos.length + media.length);
    return LibrarySnapshot(
      folderPath: path,
      books: found,
      photos: photos,
      mediaFiles: media,
    );
  }

  Future<List<EpubBook>> countWords(List<EpubBook> pending) => mapLimit(
    pending,
    2,
    (b) async => b.copyWith(wordCount: await books.countWords(b.path)),
  );
}
