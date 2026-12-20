import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:galley/galley.dart';
import 'package:poliplay/mobi_reader.dart';

Uint8List fixture(List<int> text, {int method = 1, int? length}) {
  final bytes = Uint8List(360 + text.length);
  final data = ByteData.sublistView(bytes);
  data.setUint16(76, 2);
  data.setUint32(78, 100);
  data.setUint32(86, 360);
  data.setUint16(100, method);
  data.setUint32(104, length ?? text.length);
  data.setUint16(108, 1);
  bytes.setAll(116, ascii.encode('MOBI'));
  data.setUint32(120, 232);
  data.setUint32(128, 65001);
  data.setUint32(136, 6);
  bytes.setAll(360, text);
  return bytes;
}

void main() {
  test('Galley opens classic MOBI chapters with stable positions', () async {
    final input = fixture(
      utf8.encode('<p>First</p><mbp:pagebreak/><p>Résumé</p>'),
    );
    final book = await EpubBook.fromBytes(mobiToEpub(input));
    final reopened = await EpubBook.fromBytes(mobiToEpub(input));
    expect(book.spine.items, hasLength(2));
    expect(await book.resourceText('c1.xhtml'), contains('Résumé'));
    expect(book.contentFingerprint, reopened.contentFingerprint);
    await book.close();
    await reopened.close();
  });
  test('PalmDOC supports overlapping references and space pairs', () async {
    final book = await EpubBook.fromBytes(
      mobiToEpub(fixture([97, 98, 99, 128, 27, 193], method: 2, length: 11)),
    );
    expect(await book.resourceText('c0.xhtml'), contains('abcabcabc A'));
    await book.close();
  });
  test('protected and malformed books fail before opening', () {
    final protected = fixture([65])..[113] = 1;
    expect(() => mobiToEpub(protected), throwsFormatException);
    expect(
      () => mobiToEpub(fixture([128, 8], method: 2)),
      throwsFormatException,
    );
    expect(() => mobiToEpub(Uint8List(0)), throwsFormatException);
  });
}
