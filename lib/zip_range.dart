import 'dart:typed_data';
import 'dart:math';

import 'package:archive/archive.dart';

// Larger books use the scanner's local-file fallback.
Future<Map<String, Uint8List>> zipReadFiles(
  Future<Uint8List> Function(int, int) read,
  int size,
  bool Function(String) want,
) async {
  if (size <= 0 || size > 32 * 1024 * 1024) {
    throw const FormatException('Use a local archive');
  }
  final bytes = Uint8List(size);
  var offset = 0;
  while (offset < size) {
    final chunk = await read(offset, min(256 * 1024, size - offset));
    if (chunk.isEmpty) throw const FormatException('Incomplete archive');
    bytes.setRange(offset, offset + chunk.length, chunk);
    offset += chunk.length;
  }
  final archive = ZipDecoder().decodeBytes(bytes);
  return {
    for (final entry in archive)
      if (entry.isFile && want(entry.name)) entry.name: entry.content,
  };
}
