import 'dart:io';

import 'package:flutter/services.dart';

final playbackChannel = MethodChannel(
  Platform.isWindows
      ? 'poliplay/windows_music'
      : Platform.isMacOS
      ? 'poliplay/macos_music'
      : 'poliplay/android_music',
);

enum MediaKind { video, music, audiobook }

class LibraryMediaFile {
  const LibraryMediaFile({
    required this.path,
    required this.name,
    required this.kind,
    this.folder,
    this.title,
    this.artist,
    this.album,
    this.number = 0,
    this.indexed = false,
  });

  final String path;
  final String name;
  final MediaKind kind;
  final String? folder;
  final String? title;
  final String? artist;
  final String? album;
  final int number;
  final bool indexed;

  String get displayName => title ?? name;
  String get artistName => artist ?? 'Unknown artist';
  String get albumName => album ?? 'Unknown album';

  bool matches(String query) => [
    name,
    displayName,
    artistName,
    albumName,
  ].any((text) => text.toLowerCase().contains(query.trim().toLowerCase()));

  Future<LibraryMediaFile> readTags() async {
    if (!Platform.isWindows || kind != MediaKind.music || indexed) return this;
    const channel = MethodChannel('poliplay/windows_music');
    try {
      final tags = await channel.invokeMapMethod<String, Object?>('tags', {'path': path});
      String? tag(String key) {
        final value = (tags?[key] as String?)?.trim();
        return value == null || value.isEmpty ? null : value;
      }

      return LibraryMediaFile(
        path: path,
        name: name,
        kind: kind,
        folder: folder,
        indexed: true,
        title: tag('title'),
        artist: tag('artist'),
        album: tag('album'),
        number: tags?['track'] as int? ?? 0,
      );
    } on PlatformException {
      return this;
    }
  }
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

  static MediaKind? kindFor(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0) return null;
    final extension = name.substring(dot).toLowerCase();
    if (extension == '.m4b') return MediaKind.audiobook;
    if (_videoExtensions.contains(extension)) return MediaKind.video;
    if (_audioExtensions.contains(extension)) return MediaKind.music;
    return null;
  }

  Future<List<LibraryMediaFile>> scan(String folderPath) async {
    final folder = Directory(folderPath);
    if (!await folder.exists()) {
      throw FileSystemException('The selected folder is not available.', folderPath);
    }

    final media = <LibraryMediaFile>[];
    await for (final entity in folder.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      final name = entity.path.split(Platform.pathSeparator).last;
      final kind = kindFor(name);
      if (kind != null) {
        media.add(await LibraryMediaFile(path: entity.path, name: name, kind: kind).readTags());
      }
    }
    media.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return media;
  }
}
