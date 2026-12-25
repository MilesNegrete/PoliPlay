import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/library_store.dart';

void main() {
  const provider = 'content://com.android.externalstorage.documents/tree/';
  const root = '${provider}primary%3ABooks';
  const nested = '${provider}primary%3ABooks%2FFiction';
  const music = '${provider}primary%3AMusic';
  const document = 'primary%3ABooks%2FFiction%2FStory.epub';
  const story = EpubBook(path: '$root/document/$document', title: 'Story');

  LibrarySnapshot folder(String uri, List<EpubBook> books) => LibrarySnapshot(
    folderPath: uri,
    books: books,
    photos: [],
    mediaFiles: [],
  );

  test('removing one grant preserves media reachable through another', () {
    const duplicate = EpubBook(
      path: '$nested/document/$document',
      title: 'Story',
    );
    final index = AndroidLibraryIndex([
      folder(root, [story]),
      folder(nested, [duplicate]),
    ]);
    final remaining = index.withoutFolder(nested);
    expect(remaining.library.books.single.path, story.path);
    expect(remaining.withoutFolder(root).folders, isEmpty);
    expect(index.folders, hasLength(2));
  });

  test('recognizes EPUBs by filename or by provider MIME type', () {
    expect(
      EpubScanner.isEpub('Rain.EPUB ', 'application/octet-stream'),
      isTrue,
    );
    expect(EpubScanner.isEpub('Rain', 'application/epub+zip'), isTrue);
    expect(EpubScanner.titleFromName('Rain.EPUB '), 'Rain');
    expect(EpubScanner.titleFromName('Rain'), 'Rain');
    expect(EpubScanner.isEpub('Rain.zip', 'application/zip'), isFalse);
  });

  test('migrates the single-folder index and persists independent rescans', () {
    final versionOne = {
      'version': 1,
      ...folder(root, [story]).toJson(),
    };
    final migrated = AndroidLibraryIndex.fromJson(versionOne);
    final withSecond = migrated.replacingFolder(folder(music, []));
    final restored = AndroidLibraryIndex.fromJson(withSecond.toJson());
    expect(restored.folders.map((entry) => entry.folderPath), [root, music]);
    expect(restored.library.folderPath, music);
    expect(
      restored.replacingFolder(folder(music, [])).library.books.single.path,
      story.path,
    );
    expect(restored.replacingFolder(folder(root, [])).library.books, isEmpty);
  });

  test(
    'merges overlapping tree grants without losing each folder membership',
    () {
      const duplicate = EpubBook(
        path: '$nested/document/$document',
        title: 'Story',
      );
      final index = AndroidLibraryIndex([
        folder(root, [story]),
        folder(nested, [duplicate]),
      ]);
      expect(index.library.books.single.path, duplicate.path);
      expect(
        index.replacingFolder(folder(nested, [])).library.books.single.path,
        story.path,
      );
    },
  );
}
