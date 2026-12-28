import 'dart:typed_data';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/folder_setup.dart';
import 'package:poliplay/library_scanner.dart';
import 'package:poliplay/work_pool.dart';
import 'package:poliplay/zip_range.dart';

void main() {
  test('scan local files with percent signs', () async {
    final dir = await Directory.systemTemp.createTemp('50%');
    addTearDown(() => dir.delete(recursive: true));
    expect(folderLabel(dir.path), contains('50%'));
    for (final file in ['song.mp3', 'lake.jpg', 'skip.xyz']) {
      await File('${dir.path}/$file').create();
    }
    final progress = <int>[];
    final result = await LibraryScanner(books: EpubScanner())
        .scanFolder(dir.path, onProgress: progress.add);
    expect(result.photos.single.name, 'lake.jpg');
    expect(result.mediaFiles.single.name, 'song.mp3');
    expect(progress.last, 2);
  });
  test('ordered concurrent mapping', () async {
    var active = 0, peak = 0;
    final result = await mapLimit([3, 2, 1], 2, (i) async {
      peak = max(peak, ++active);
      await Future<void>.delayed(Duration(milliseconds: i));
      active--;
      return i * 2;
    });
    expect(peak, 2);
    expect(result, [6, 4, 2]);
  });
  test('read selected archive entries across short reads', () async {
    final data = ZipEncoder().encode(
      Archive()
        ..addFile(ArchiveFile.string('a', 'abc'))
        ..addFile(ArchiveFile.string('b', 'xyz')),
    );
    final files = await zipReadFiles(
      (offset, len) async =>
          Uint8List.fromList(data.sublist(offset, offset + min(len, 8))),
      data.length,
      (name) => name == 'b',
    );
    expect(files.keys, ['b']);
    expect(files['b'], 'xyz'.codeUnits);
  });
}
