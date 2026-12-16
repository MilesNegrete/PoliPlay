import 'dart:io';

class LibraryPhoto {
  const LibraryPhoto({required this.path, required this.name});

  final String path;
  final String name;
}

class PhotoScanner {
  static const _extensions = {
    '.jpg', '.jpeg', '.png', '.gif', '.bmp', '.webp',
  };

  Future<List<LibraryPhoto>> scan(String folderPath) async {
    final folder = Directory(folderPath);
    if (!await folder.exists()) {
      throw FileSystemException('The selected folder is not available.', folderPath);
    }

    final photos = <LibraryPhoto>[];
    await for (final entity in folder.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.path.split(Platform.pathSeparator).last;
      final dot = name.lastIndexOf('.');
      if (dot < 0 || !_extensions.contains(name.substring(dot).toLowerCase())) continue;
      photos.add(LibraryPhoto(path: entity.path, name: name));
    }
    photos.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return photos;
  }
}
