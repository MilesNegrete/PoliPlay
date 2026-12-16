import 'dart:io';

enum MediaKind { video, music, audiobook }

class LibraryMediaFile {
  const LibraryMediaFile({
    required this.path,
    required this.name,
    required this.kind,
  });

  final String path;
  final String name;
  final MediaKind kind;
}

class MediaScanner {
  static const _videoExtensions = {
    '.mp4',
    '.m4v',
    '.mov',
    '.mkv',
    '.avi',
    '.webm',
    '.mpeg',
    '.mpg',
    '.wmv',
    '.3gp',
    '.ts',
    '.m2ts',
    '.vob',
    '.ogv',
    '.flv',
  };
  static const _audioExtensions = {
    '.mp3',
    '.m4a',
    '.aac',
    '.wav',
    '.flac',
    '.ogg',
    '.opus',
    '.wma',
    '.aiff',
    '.alac',
    '.ape',
    '.mid',
    '.midi',
    '.amr',
    '.3ga',
  };

  Future<List<LibraryMediaFile>> scan(String folderPath) async {
    final folder = Directory(folderPath);
    if (!await folder.exists()) {
      throw FileSystemException(
        'The selected folder is not available.',
        folderPath,
      );
    }

    final media = <LibraryMediaFile>[];
    await for (final entity in folder.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final name = entity.path.split(Platform.pathSeparator).last;
      final dot = name.lastIndexOf('.');
      if (dot < 0) continue;
      final extension = name.substring(dot).toLowerCase();
      final kind = extension == '.m4b'
          ? MediaKind.audiobook
          : _videoExtensions.contains(extension)
          ? MediaKind.video
          : _audioExtensions.contains(extension)
          ? MediaKind.music
          : null;
      if (kind != null) {
        media.add(LibraryMediaFile(path: entity.path, name: name, kind: kind));
      }
    }
    media.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return media;
  }
}
