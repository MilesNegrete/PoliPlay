import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:xml/xml.dart';

Map<String, String> packageFields(XmlDocument doc) {
  final fields = <String, String>{};
  for (final e in doc.descendants.whereType<XmlElement>()) {
    final key =
        e.getAttribute('property') ?? e.getAttribute('name') ?? e.name.local;
    final field = switch (key) {
      'identifier' || 'ISBN' || 'isbn' => 'identifier',
      'language' || 'Lang' => 'language',
      'belongs-to-collection' || 'calibre:series' || 'series' => 'series',
      'calibre:series_index' || 'group-position' => 'seriesIndex',
      'edition' || 'calibre:edition' => 'edition',
      'title' => 'title',
      'creator' => 'author',
      _ => null,
    };
    if (field == null) continue;
    final value = (e.getAttribute('content') ?? e.innerText).trim();
    if (value.isNotEmpty) {
      if (field == 'identifier' && fields.containsKey(field)) {
        fields[field] = '${fields[field]}|$value';
      } else {
        fields.putIfAbsent(field, () => value);
      }
    }
  }
  return fields;
}

Map<String, String> fieldsFromBytes(
  String format,
  Uint8List head, [
  Uint8List? tail,
]) {
  if (format == 'mobi') return mobiFields(head);
  var text = latin1.decode(head);
  if (tail != null && tail.isNotEmpty) {
    text += '\n${latin1.decode(tail)}';
  }
  return pdfFields(text);
}

Future<Map<String, String>> readFields(File file, String format) async {
  final handle = await file.open();
  try {
    const limit = 1024 * 1024;
    final head = await handle.read(limit);
    if (format == 'mobi') return fieldsFromBytes(format, head);
    final length = await handle.length();
    Uint8List? tail;
    if (length > limit) {
      await handle.setPosition(length > 2 * limit ? length - limit : limit);
      tail = await handle.read(limit);
    }
    return fieldsFromBytes(format, head, tail);
  } finally {
    await handle.close();
  }
}

Map<String, String> pdfFields(String text) {
  final fields = <String, String>{};
  final start = text.indexOf('<x:xmpmeta');
  final end = text.indexOf('</x:xmpmeta>', start < 0 ? 0 : start);
  if (start >= 0 && end > start) {
    try {
      fields.addAll(
        packageFields(
          XmlDocument.parse(
            utf8.decode(
              latin1.encode(text.substring(start, end + 12)),
              allowMalformed: true,
            ),
          ),
        ),
      );
    } on XmlException {
      /* Fall back to Info. */
    }
  }
  for (final m in RegExp(
    r'/(Title|Author|Lang|ISBN|Series|Edition)\s*(?:\(((?:\\.|[^()\\])*)\)|<([a-fA-F0-9]+)>)',
  ).allMatches(text)) {
    final hex = m[3];
    final bytes = hex == null
        ? latin1.encode(m[2]!.replaceAllMapped(RegExp(r'\\(.)'), (m) => m[1]!))
        : [
            for (int i = 0; i + 1 < hex.length; i += 2)
              int.parse(hex.substring(i, i + 2), radix: 16),
          ];
    final value = bytes.length >= 2 && bytes[0] == 254 && bytes[1] == 255
        ? String.fromCharCodes([
            for (int i = 2; i + 1 < bytes.length; i += 2)
              bytes[i] * 256 + bytes[i + 1],
          ])
        : latin1.decode(bytes);
    final key = switch (m[1]) {
      'Lang' => 'language',
      'ISBN' => 'identifier',
      _ => m[1]!.toLowerCase(),
    };
    if (value.trim().isNotEmpty) fields.putIfAbsent(key, () => value.trim());
  }
  return fields;
}

Map<String, String> mobiFields(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  int word(int p) => data.getUint32(p);
  final record = word(78), header = record + 16;
  String raw(int p, int n) => latin1.decode(bytes.sublist(p, p + n));
  if (raw(header, 4) != 'MOBI') return {};
  String decode(int p, int n) => word(header + 12) == 65001
      ? utf8.decode(bytes.sublist(p, p + n), allowMalformed: true)
      : raw(p, n);
  final fields = <String, String>{};
  final length = word(header + 72);
  if (length > 0 && record + word(header + 68) + length <= bytes.length) {
    fields['title'] = decode(record + word(header + 68), length);
  }
  final ext = header + word(header + 4);
  if (ext + 12 > bytes.length || raw(ext, 4) != 'EXTH') return fields;
  var p = ext + 12;
  for (int i = 0; i < word(ext + 8) && p + 8 <= bytes.length; i++) {
    final size = word(p + 4);
    if (size < 8 || p + size > bytes.length || p + size > ext + word(ext + 4)) {
      break;
    }
    final key = const {
      100: 'author',
      104: 'identifier',
      113: 'identifier',
      503: 'title',
      524: 'language',
    }[word(p)];
    if (key != null && size > 8) fields[key] = decode(p + 8, size - 8).trim();
    p += size;
  }
  return fields;
}
