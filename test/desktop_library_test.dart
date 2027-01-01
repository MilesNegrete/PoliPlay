import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/folder_setup.dart';
import 'package:poliplay/library_store.dart';
import 'package:poliplay/media_scanner.dart';
import 'package:poliplay/photo_scanner.dart';

void main() {
  late Directory root;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('poliplay-desktop-');
  });
  tearDown(() => root.delete(recursive: true));

  LibrarySnapshot folder(
    String path, {
    List<EpubBook> books = const [],
    List<LibraryPhoto> photos = const [],
    List<LibraryMediaFile> mediaFiles = const [],
  }) => LibrarySnapshot(
    folderPath: path,
    books: books,
    photos: photos,
    mediaFiles: mediaFiles,
  );

  test('item removal survives reload across overlapping folders and leaves files intact', () async {
    final file = await File('${root.path}/story.m4b').writeAsString('audio');
    final audio = LibraryMediaFile(
      path: file.path,
      name: 'story.m4b',
      kind: MediaKind.audiobook,
    );
    final index = AndroidLibraryIndex([
      folder(
        root.path,
        books: const [
          EpubBook(path: 'keep', title: 'Keep'),
          EpubBook(path: 'book', title: 'Book'),
        ],
        photos: const [LibraryPhoto(path: 'photo', name: 'p.jpg')],
        mediaFiles: [audio],
      ),
      folder(root.parent.path, mediaFiles: [audio]),
    ]);
    final next = index.withoutItems({'book', 'photo', file.path});
    final restored = AndroidLibraryIndex.fromJson(next.toJson());
    expect(restored.folders, hasLength(2));
    expect(restored.library.books.single.path, 'keep');
    expect(restored.library.photos, isEmpty);
    expect(restored.library.mediaFiles, isEmpty);
    expect(await file.readAsString(), 'audio');
    expect(
      restored
          .replacingFolder(index.folders.first)
          .library
          .mediaFiles
          .single
          .path,
      file.path,
    );
  });

  test('migrates a single saved folder and keeps later folders', () async {
    final store = LibraryStore(directory: root);
    final indexFile = File('${root.path}/poliplay/library.json');
    await indexFile.parent.create(recursive: true);
    await indexFile.writeAsString(
      jsonEncode({
        'version': 1,
        'folderPath': '/Volumes/BulkSSD/Book',
        'macOSBookmark': 'legacy-bookmark',
        'books': [
          {'path': '/Volumes/BulkSSD/Book/Novel.epub', 'title': 'Novel'},
        ],
        'photos': [],
        'mediaFiles': [],
      }),
    );

    final migrated = await store.loadIndex();
    expect(migrated.folders.single.folderPath, '/Volumes/BulkSSD/Book');
    expect(migrated.library.books.single.title, 'Novel');

    final withMusic = migrated.replacingFolder(
      folder(
        '/Volumes/BulkSSD/Music',
        mediaFiles: const [
          LibraryMediaFile(
            path: '/Volumes/BulkSSD/Music/Song.mp3',
            name: 'Song.mp3',
            kind: MediaKind.music,
          ),
        ],
      ),
    );
    final withPhotos = withMusic.replacingFolder(
      folder(
        '/Volumes/OtherSSD/Pictures',
        photos: const [
          LibraryPhoto(
            path: '/Volumes/OtherSSD/Pictures/Lake.jpg',
            name: 'Lake',
          ),
        ],
      ),
    );
    await store.saveIndex(withPhotos);

    final restored = await LibraryStore(directory: root).loadIndex();
    expect(restored.folders.map((entry) => entry.folderPath), [
      '/Volumes/BulkSSD/Book',
      '/Volumes/BulkSSD/Music',
      '/Volumes/OtherSSD/Pictures',
    ]);
    expect(restored.library.books, hasLength(1));
    expect(restored.library.mediaFiles, hasLength(1));
    expect(restored.library.photos, hasLength(1));

    final saved = jsonDecode(await indexFile.readAsString()) as Map;
    expect(saved['version'], 2);
    if (Platform.isMacOS) {
      expect(saved['macOSBookmarks'], isA<Map>());
      expect(
        (saved['macOSBookmarks'] as Map)['/Volumes/BulkSSD/Book'],
        'legacy-bookmark',
      );
    }
  });

  test('rescanning or removing one folder leaves the others in place', () {
    final books = folder(
      '/Volumes/A/Books',
      books: const [EpubBook(path: '/Volumes/A/Books/One.epub', title: 'One')],
    );
    final music = folder(
      '/Volumes/A/Music',
      mediaFiles: const [
        LibraryMediaFile(
          path: '/Volumes/A/Music/Song.mp3',
          name: 'Song.mp3',
          kind: MediaKind.music,
        ),
      ],
    );
    final index = AndroidLibraryIndex([books, music]);
    expect(
      index.replacingFolder(folder('/Volumes/A/Books')).library.mediaFiles,
      hasLength(1),
    );
    expect(index.withoutFolder('/Volumes/A/Music').library.books, hasLength(1));
    expect(
      index.withoutFolder('/Volumes/A/Books').library.mediaFiles,
      hasLength(1),
    );
  });

  test('scan batches merge into a folder without dropping earlier items', () {
    final books = folder(
      '/Volumes/A/Books',
      books: const [EpubBook(path: '/Volumes/A/Books/One.epub', title: 'One')],
    );
    final index = AndroidLibraryIndex([books]);
    final firstBatch = index.mergingFolder(
      folder(
        '/Volumes/A/Books',
        books: const [
          EpubBook(path: '/Volumes/A/Books/Two.epub', title: 'Two'),
        ],
      ),
    );
    expect(firstBatch.library.books.map((book) => book.title), ['One', 'Two']);
    final added = const AndroidLibraryIndex().mergingFolder(
      folder(
        '/Volumes/A/Music',
        mediaFiles: const [
          LibraryMediaFile(
            path: '/Volumes/A/Music/Song.mp3',
            name: 'Song.mp3',
            kind: MediaKind.music,
          ),
        ],
      ),
    );
    expect(added.library.mediaFiles, hasLength(1));
  });

  test('saved AppleDouble sidecars are dropped when the library loads', () {
    final snapshot = LibrarySnapshot.fromJson({
      'folderPath': '/Volumes/BulkSSD/Movies',
      'books': [
        {'path': '/Volumes/BulkSSD/Movies/Novel.epub', 'title': 'Novel'},
        {'path': '/Volumes/BulkSSD/Movies/._Novel.epub', 'title': 'Sidecar'},
      ],
      'photos': [
        {'path': '/Volumes/BulkSSD/Movies/Lake.jpg', 'name': 'Lake.jpg'},
        {'path': '/Volumes/BulkSSD/Movies/._Lake.jpg', 'name': '._Lake.jpg'},
      ],
      'mediaFiles': [
        {
          'path': '/Volumes/BulkSSD/Movies/SUPERMAN T.A.S. - S03 E07 - In Brightest Day (1080p - HMax Web-DL).mp4',
          'name': 'SUPERMAN T.A.S. - S03 E07 - In Brightest Day (1080p - HMax Web-DL).mp4',
          'kind': 'video',
        },
        {
          'path': '/Volumes/BulkSSD/Movies/._SUPERMAN T.A.S. - S03 E07 - In Brightest Day (1080p - HMax Web-DL).mp4',
          'name': '._SUPERMAN T.A.S. - S03 E07 - In Brightest Day (1080p - HMax Web-DL).mp4',
          'kind': 'video',
        },
        {
          'path': '/Volumes/BulkSSD/Movies/episode.mkv',
          'name': 'episode.mkv',
          'kind': 'video',
        },
      ],
    });
    expect(snapshot.books.map((book) => book.title), ['Novel']);
    expect(snapshot.photos.map((photo) => photo.name), ['Lake.jpg']);
    expect(snapshot.mediaFiles.map((file) => file.name), [
      'SUPERMAN T.A.S. - S03 E07 - In Brightest Day (1080p - HMax Web-DL).mp4',
      'episode.mkv',
    ]);
  });

  test('folder labels include the volume name', () {
    expect(folderLabel('/Volumes/BulkSSD/Book'), 'BulkSSD / Book');
    expect(folderLabel('/Users/me/Music'), 'Music');
  });
}
