import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:xml/xml.dart';

const _pageLimit = 12000000;
const _infoLimit = 2000000;

bool isComicPageName(String name) {
  final normalized = name.replaceAll('\\', '/');
  final lower = normalized.toLowerCase();
  if (lower.contains('__macosx/')) return false;
  final base = lower.split('/').last;
  if (base.isEmpty || base.startsWith('.')) return false;
  return base.endsWith('.jpg') ||
      base.endsWith('.jpeg') ||
      base.endsWith('.png') ||
      base.endsWith('.gif') ||
      base.endsWith('.webp') ||
      base.endsWith('.bmp');
}

bool isComicInfoName(String name) {
  final base = name.replaceAll('\\', '/').split('/').last.toLowerCase();
  return base == 'comicinfo.xml';
}

int naturalCompare(String a, String b) {
  final left = a.toLowerCase();
  final right = b.toLowerCase();
  var i = 0, j = 0;
  while (i < left.length && j < right.length) {
    final aDigit = _digit(left.codeUnitAt(i));
    final bDigit = _digit(right.codeUnitAt(j));
    if (aDigit && bDigit) {
      var i2 = i, j2 = j;
      while (i2 < left.length && _digit(left.codeUnitAt(i2))) {
        i2++;
      }
      while (j2 < right.length && _digit(right.codeUnitAt(j2))) {
        j2++;
      }
      final order = int.parse(left.substring(i, i2))
          .compareTo(int.parse(right.substring(j, j2)));
      if (order != 0) return order;
      i = i2;
      j = j2;
    } else {
      final order = left.codeUnitAt(i).compareTo(right.codeUnitAt(j));
      if (order != 0) return order;
      i++;
      j++;
    }
  }
  return (left.length - i).compareTo(right.length - j);
}

bool _digit(int code) => code >= 48 && code <= 57;

Map<String, String> comicInfoFields(String xml) {
  final fields = <String, String>{};
  final document = XmlDocument.parse(xml);
  String? value(String name) {
    final lower = name.toLowerCase();
    for (final element in document.descendants.whereType<XmlElement>()) {
      if (element.name.local.toLowerCase() != lower) continue;
      final text = element.innerText.trim();
      if (text.isNotEmpty) return text;
    }
    return null;
  }

  void put(String key, String? text) {
    if (text != null && text.isNotEmpty) fields[key] = text;
  }

  put('title', value('Title'));
  put('author', value('Writer'));
  put('series', value('Series'));
  put('seriesIndex', value('Number'));
  put('language', value('LanguageISO'));
  put('identifier', value('GTIN'));
  put('publisher', value('Publisher'));
  put('year', value('Year'));
  put('description', value('Summary'));
  final manga = value('Manga')?.toLowerCase();
  if (manga == 'yesandrighttoleft') fields['manga'] = 'rtl';
  if ((fields['title'] ?? '').isEmpty) {
    final series = fields['series'];
    final number = fields['seriesIndex'];
    if (series != null) {
      fields['title'] = number == null ? series : '$series #$number';
    }
  }
  return fields;
}

class CbzArchive {
  CbzArchive._(this._input, this._archive, this.pages, this.fields);

  final InputFileStream _input;
  final Archive _archive;
  final List<String> pages;
  final Map<String, String> fields;

  bool get rightToLeft => fields['manga'] == 'rtl';

  static CbzArchive open(String path) {
    final input = InputFileStream(path);
    try {
      final archive = ZipDecoder().decodeStream(input);
      return CbzArchive._(
        input,
        archive,
        comicPages(archive),
        comicFields(archive),
      );
    } catch (_) {
      input.closeSync();
      rethrow;
    }
  }

  Uint8List pageBytes(int index) {
    if (index < 0 || index >= pages.length) {
      throw RangeError.index(index, pages, 'page');
    }
    final bytes = fileBytes(pages[index]);
    if (bytes == null) {
      throw const FormatException('This comic page is missing.');
    }
    return bytes;
  }

  Uint8List? fileBytes(String name, {int limit = 0}) {
    final entry = _archive.findFile(name);
    if (entry == null || !entry.isFile) return null;
    if (limit > 0 && (entry.size <= 0 || entry.size > limit)) return null;
    return Uint8List.fromList(entry.content);
  }

  void close() => _input.closeSync();
}

List<String> comicPages(Archive archive) {
  final pages = [
    for (final file in archive.files)
      if (file.isFile && isComicPageName(file.name)) file.name,
  ]..sort(naturalCompare);
  return pages;
}

Map<String, String> comicFields(Archive archive) {
  for (final file in archive.files) {
    if (!file.isFile || !isComicInfoName(file.name) || file.size > _infoLimit) {
      continue;
    }
    try {
      return comicInfoFields(utf8.decode(file.content, allowMalformed: true));
    } catch (_) {
      return {};
    }
  }
  return {};
}

Map<String, String> cbzFields(String path) {
  final archive = CbzArchive.open(path);
  try {
    return archive.fields;
  } finally {
    archive.close();
  }
}

Uint8List? cbzCover(String path) {
  final archive = CbzArchive.open(path);
  try {
    final named = archive.pages.where((name) {
      final base = name.replaceAll('\\', '/').split('/').last.toLowerCase();
      return base.contains('cover');
    });
    for (final name in [...named, ...archive.pages]) {
      final bytes = archive.fileBytes(name, limit: _pageLimit);
      if (bytes != null) return bytes;
    }
    return null;
  } finally {
    archive.close();
  }
}
