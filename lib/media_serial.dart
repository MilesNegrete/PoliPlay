import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'android_library.dart';
import 'isbn_lookup.dart';
import 'media_scanner.dart';

String bookPrefix(String? isbn) => 'B${normalizeIsbn(isbn ?? '') ?? ''}';

String mediaPrefix(LibraryMediaFile file, Map<String, String>? fields) {
  final location =
      (file.folder ??
              (file.path.startsWith('content://')
                  ? Uri.tryParse(file.path)?.pathSegments.lastOrNull ?? ''
                  : file.path))
          .replaceAll('\\', '/');
  if (file.kind == MediaKind.audiobook) return 'B';
  if (file.kind == MediaKind.music) {
    final override = fields?['Podcast'];
    final podcast = override != null
        ? override == 'true'
        : RegExp(
            r'(^|[/:])podcasts?(/|$)',
            caseSensitive: false,
          ).hasMatch(location);
    return podcast ? 'P' : 'C';
  }
  switch (fields?['Video type']) {
    case 'Series':
      return 'S';
    case 'Movie':
      return 'M';
    case 'Web video':
      return 'W';
  }
  final source = '$location/${file.name}';
  if ([
        'Series',
        'Season',
        'Episode',
      ].any((k) => (fields?[k] ?? '').trim().isNotEmpty) ||
      RegExp(
        r'\b(?:s\d{1,3}e\d+|\d{1,2}x\d{2}|tv[ _-]?shows?|web[ _-]?(?:shows?|series)|series)\b',
        caseSensitive: false,
      ).hasMatch(source)) {
    return 'S';
  }
  return RegExp(
        r'\b(?:youtube|youtu\.be|web[ _-]?videos?)\b|\[[\w-]{11}\]',
        caseSensitive: false,
      ).hasMatch(source)
      ? 'W'
      : 'M';
}

// Bound I/O for large videos. Keep the longer fingerprint for catalog matching.
Future<String?> mediaFingerprint(String path) async {
  try {
    final size = await AndroidLibrary.fileSize(path);
    if (size <= 0) return null;
    const block = 16384;
    final bytes = utf8.encode('$size:').toList();
    final length = min(size, block);
    for (final offset in {0, (size - length) ~/ 2, size - length}) {
      final part = await AndroidLibrary.readRange(path, offset, length);
      if (part.length != length) return null;
      bytes.addAll(part);
    }
    return sha256.convert(bytes).toString();
  } on FileSystemException {
    return null;
  } on PlatformException {
    return null;
  }
}

String mediaSerial(String prefix, String fingerprint) {
  final number = int.parse(fingerprint.substring(0, 12), radix: 16) % 100000000;
  return prefix + number.toString().padLeft(8, '0');
}

class SerialLabel extends StatelessWidget {
  const SerialLabel(this.path, this.prefix, {super.key});
  final String path;
  final String prefix;
  @override
  Widget build(BuildContext context) => FutureBuilder<String?>(
    future: mediaFingerprint(path),
    builder: (_, value) => SelectableText(
      'Serial number: ${value.hasData
          ? mediaSerial(prefix, value.data!)
          : value.connectionState == ConnectionState.done
          ? "Unavailable"
          : "…"}',
    ),
  );
}
