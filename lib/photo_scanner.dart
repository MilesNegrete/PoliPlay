import 'dart:io';

import 'media_scanner.dart';

class LibraryPhoto {
  const LibraryPhoto({
    required this.path,
    required this.name,
    this.size = 0,
    this.modified = 0,
  });

  final String path;
  final String name;
  final int size;
  final int modified;

  bool sameFile(int size, int modified) =>
      size > 0 &&
      modified > 0 &&
      this.size == size &&
      this.modified == modified;
}

class PhotoScanner {
  static const _extensions = {'.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp'};

  static bool supports(String name) {
    final dot = name.lastIndexOf('.');
    return dot >= 0 && _extensions.contains(name.substring(dot).toLowerCase());
  }

  Future<List<LibraryPhoto>> scan(String folderPath) async {
    final folder = Directory(folderPath);
    if (!await folder.exists()) {
      throw FileSystemException(
        'The selected folder is not available.',
        folderPath,
      );
    }

    final photos = <LibraryPhoto>[];
    await for (final entity in folder.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      if (isIgnoredLibrarySidecar(entity.path)) continue;
      final name = entity.path.split(Platform.pathSeparator).last;
      if (!supports(name)) continue;
      final stat = await entity.stat();
      photos.add(
        LibraryPhoto(
          path: entity.path,
          name: name,
          size: stat.size,
          modified: stat.modified.millisecondsSinceEpoch,
        ),
      );
    }
    photos.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return photos;
  }
}
