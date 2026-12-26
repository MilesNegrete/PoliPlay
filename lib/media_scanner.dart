import 'dart:io';

import 'package:flutter/services.dart';

final playbackChannel = MethodChannel(
  Platform.isWindows
      ? 'poliplay/windows_music'
      : Platform.isMacOS
      ? 'poliplay/macos_music'
      : Platform.isIOS
      ? 'poliplay/ios_music'
      : 'poliplay/android_music',
);

enum MediaKind { video, music, audiobook }

/// macOS writes AppleDouble sidecars named `._filename` and `__MACOSX` folders.
/// Those files keep the original extension, so scanners must skip them.
bool isIgnoredLibrarySidecar(String pathOrName) {
  final parts = pathOrName.replaceAll('\\', '/').split('/');
  if (parts.contains('__MACOSX')) return true;
  return parts.isNotEmpty && parts.last.startsWith('._');
}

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
    this.size = 0,
    this.modified = 0,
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
  final int size;
  final int modified;

  bool sameFile(int size, int modified) =>
      size > 0 &&
      modified > 0 &&
      this.size == size &&
      this.modified == modified;

  String get displayName => title ?? name;
  String get artistName => artist ?? 'Unknown artist';
  String get albumName => album ?? 'Unknown album';

  bool matches(String query) => [
    name,
    path,
    ?folder,
    displayName,
    if (kind == MediaKind.music) ...[artistName, albumName],
  ].any((text) => text.toLowerCase().contains(query.trim().toLowerCase()));

  Future<LibraryMediaFile> readTags() async {
    if (!Platform.isWindows || kind != MediaKind.music || indexed) return this;
    const channel = MethodChannel('poliplay/windows_music');
    try {
      final tags = await channel.invokeMapMethod<String, Object?>('tags', {
        'path': path,
      });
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
        size: size,
        modified: modified,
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

  static MediaKind? kindFor(String name, [String? mimeType]) {
    final trimmed = name.trim();
    final dot = trimmed.lastIndexOf('.');
    if (dot >= 0) {
      final extension = trimmed.substring(dot).toLowerCase();
      if (extension == '.m4b') return MediaKind.audiobook;
      if (_videoExtensions.contains(extension)) return MediaKind.video;
      if (_audioExtensions.contains(extension)) return MediaKind.music;
    }
    final mime = mimeType?.split(';').first.trim().toLowerCase();
    if (mime == null || mime.isEmpty) return null;
    if (mime == 'video/mp4' ||
        mime == 'application/mp4' ||
        mime == 'video/x-matroska' ||
        mime == 'video/mkv' ||
        mime.startsWith('video/')) {
      return MediaKind.video;
    }
    if (mime == 'audio/mp4' || mime.startsWith('audio/')) {
      return MediaKind.music;
    }
    return null;
  }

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
      if (isIgnoredLibrarySidecar(entity.path)) continue;
      final name = entity.path.split(Platform.pathSeparator).last;
      final kind = kindFor(name);
      if (kind != null) {
        final stat = await entity.stat();
        media.add(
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
    media.sort((a, b) => a.path.toLowerCase().compareTo(b.path.toLowerCase()));
    return media;
  }
}
