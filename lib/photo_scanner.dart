import 'dart:io';

import 'media_scanner.dart';

class LibraryPhoto {
  const LibraryPhoto({required this.path, required this.name});

  final String path;
  final String name;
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
      photos.add(LibraryPhoto(path: entity.path, name: name));
    }
    photos.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return photos;
  }
}
