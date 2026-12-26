import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:html/parser.dart' as html;
import 'package:path_provider/path_provider.dart';

Future<Uint8List> openMobi(String path) =>
    Isolate.run(() async => mobiToEpub(await File(path).readAsBytes()));

Future<String?> cachedMobiEpub(String path) async {
  try {
    final stat = await File(path).stat();
    final root = await getApplicationSupportDirectory();
    final dir = Directory('${root.path}/poliplay/mobi');
    await dir.create(recursive: true);
    final key = sha256
        .convert(
          utf8.encode(
            '$path:${stat.size}:${stat.modified.millisecondsSinceEpoch}',
          ),
        )
        .toString();
    final cached = File('${dir.path}/$key.epub');
    if (await cached.exists() && await cached.length() > 0) return cached.path;
    final bytes = await openMobi(path);
    final temporary = File('${cached.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    await temporary.rename(cached.path);
    return cached.path;
  } catch (_) {
    return null;
  }
}

// Classic MOBI stores HTML in independently compressed Palm database records.
// Repackage in memory so Galley handles pagination, appearance and resume.
Uint8List mobiToEpub(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  int u16(int p) => data.getUint16(p);
  int u32(int p) => data.getUint32(p);
  Never invalid() => throw const FormatException('Damaged MOBI file.');
  if (bytes.length < 86) invalid();
  final count = u16(76);
  if (count < 2 || 78 + 8 * count > bytes.length) invalid();
  final offsets = [
    for (int i = 0; i < count; i++) u32(78 + i * 8),
    bytes.length,
  ];
  for (int i = 0; i < count; i++) {
    if (offsets[i] > offsets[i + 1]) invalid();
  }
  final r = offsets.first;
  if (offsets[1] - r < 112 ||
      latin1.decode(bytes.sublist(r + 16, r + 20)) != 'MOBI') {
    invalid();
  }
  if (u16(r + 12) != 0) {
    throw const FormatException('Protected MOBI books cannot be opened.');
  }
  final method = u16(r), length = u32(r + 4), records = u16(r + 8);
  if (u32(r + 36) >= 8 || (method != 1 && method != 2)) {
    throw const FormatException(
      'Unsupported MOBI version or compression. Use a classic MOBI or EPUB edition.',
    );
  }
  if (records >= count ||
      length == 0 ||
      length > 64 * 1024 * 1024 ||
      length > records * 65536) {
    invalid();
  }
  final flags = u32(r + 20) >= 228 && offsets[1] - r >= 244 ? u16(r + 242) : 0;
  final output = BytesBuilder(copy: false);
  for (int i = 1; i <= records; i++) {
    final start = offsets[i];
    var end = offsets[i + 1];
    // Strip trailing index entries, then overlapping multibyte characters.
    for (int mask = flags >> 1; mask != 0; mask >>= 1) {
      if (mask.isEven) continue;
      var size = 0;
      for (int j = 0; j < 4; j++) {
        if (end - 1 - j < start) invalid();
        final b = bytes[end - 1 - j];
        size |= (b & 127) << (7 * j);
        if (b >= 128) break;
      }
      end -= size;
    }
    if (flags.isOdd) {
      if (end <= start) invalid();
      end -= 1 + (bytes[end - 1] & 3);
    }
    if (end < start) invalid();
    final block = Uint8List.sublistView(bytes, start, end);
    output.add(method == 1 ? block : _palmDoc(block));
    if (output.length > length + 65536) invalid();
  }
  if (output.length < length) invalid();
  final raw = Uint8List.sublistView(output.takeBytes(), 0, length);
  final markup = switch (u32(r + 28)) {
    65001 => utf8.decode(raw, allowMalformed: true),
    1252 => String.fromCharCodes(
      raw.map(
        (b) => b >= 128 && b < 160
            ? '€�‚ƒ„…†‡ˆ‰Š‹Œ�Ž��‘’“”•–—˜™š›œ�žŸ'.codeUnitAt(b - 128)
            : b,
      ),
    ),
    _ => throw const FormatException('Unsupported MOBI character encoding.'),
  };
  final archive = Archive();
  void add(String path, List<int> content) {
    archive.addFile(
      ArchiveFile(path, content.length, content)..lastModTime = 946684800,
    );
  }

  void write(String path, String content) => add(path, utf8.encode(content));
  write('mimetype', 'application/epub+zip');
  write(
    'META-INF/container.xml',
    '<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container"><rootfiles><rootfile full-path="book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>',
  );
  final manifest = StringBuffer(), spine = StringBuffer();
  final firstImage = u32(r + 108);
  final images = <int, String>{};
  var chapters = 0;
  for (final chunk in markup.split(
    RegExp(r'<mbp:pagebreak\b[^>]*>', caseSensitive: false),
  )) {
    final body = html.parse(chunk).body!;
    for (final e in body.querySelectorAll('script,iframe,object,embed,link')) {
      e.remove();
    }
    for (final img in body.querySelectorAll('img')) {
      final index = int.tryParse(img.attributes['recindex'] ?? '') ?? 0;
      final n = firstImage + index - 1;
      if (index < 1 || n < 1 || n >= count || offsets[n + 1] - offsets[n] < 4) {
        img.remove();
        continue;
      }
      final path = images.putIfAbsent(n, () {
        final type = switch (bytes[offsets[n]]) {
          255 => 'jpeg',
          137 => 'png',
          71 => 'gif',
          _ => '',
        };
        if (type.isEmpty) return '';
        final name = 'image$n.$type';
        add(name, Uint8List.sublistView(bytes, offsets[n], offsets[n + 1]));
        manifest.write(
          '<item id="i$n" href="$name" media-type="image/$type"/>',
        );
        return name;
      });
      if (path.isEmpty) {
        img.remove();
      } else {
        img.attributes['src'] = path;
      }
    }
    if (body.text.trim().isEmpty && body.querySelector('img') == null) continue;
    final id = 'c${chapters++}';
    write(
      '$id.xhtml',
      '<html xmlns="http://www.w3.org/1999/xhtml"><head><title>$id</title></head><body>${body.innerHtml}</body></html>',
    );
    manifest.write(
      '<item id="$id" href="$id.xhtml" media-type="application/xhtml+xml"/>',
    );
    spine.write('<itemref idref="$id"/>');
  }
  if (chapters == 0) invalid();
  write(
    'book.opf',
    '<package xmlns="http://www.idpf.org/2007/opf" version="2.0" unique-identifier="uid"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="uid">mobi-${getCrc32(raw)}</dc:identifier><dc:title>MOBI</dc:title><dc:language>und</dc:language></metadata><manifest>$manifest</manifest><spine>$spine</spine></package>',
  );
  return Uint8List.fromList(ZipEncoder().encode(archive));
}

Uint8List _palmDoc(Uint8List input) {
  final out = <int>[];
  for (int i = 0; i < input.length;) {
    final b = input[i++];
    if (b >= 1 && b <= 8) {
      if (i + b > input.length) {
        throw const FormatException('Incomplete MOBI literal.');
      }
      out.addAll(input.getRange(i, i + b));
      i += b;
    } else if (b < 128) {
      out.add(b);
    } else if (b >= 192) {
      out
        ..add(32)
        ..add(b ^ 128);
    } else {
      if (i == input.length) {
        throw const FormatException('Incomplete MOBI reference.');
      }
      final pair = ((b & 63) << 8) | input[i++];
      final distance = pair >> 3;
      if (distance == 0 || distance > out.length) {
        throw const FormatException('Invalid MOBI reference.');
      }
      for (int j = 0; j < (pair & 7) + 3; j++) {
        out.add(out[out.length - distance]);
      }
    }
    if (out.length > 65536) {
      throw const FormatException('Oversized MOBI record.');
    }
  }
  return Uint8List.fromList(out);
}
