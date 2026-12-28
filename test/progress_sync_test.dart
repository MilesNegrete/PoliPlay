import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:galley/galley.dart' as galley;
import 'package:poliplay/epub_scanner.dart';
import 'package:poliplay/mobi_reader.dart';
import 'package:poliplay/progress_sync.dart';
import 'package:poliplay/reader_state_store.dart';
import 'package:poliplay/video_history.dart';

import 'mobi_reader_test.dart' show fixture;

void main() {
  for (final format in ['epub', 'mobi']) {
    test(
      '$format transfers resume coordinates without local paths or reading activity',
      () async {
        final root = await Directory.systemTemp.createTemp();
        addTearDown(() => root.delete(recursive: true));
        final mobi = fixture(
          '<p>Chapter one</p><mbp:pagebreak/><p>Chapter two</p>'.codeUnits,
        );
        final epub = mobiToEpub(mobi);
        final opened = await galley.EpubBook.fromBytes(epub);
        final key = opened.contentFingerprint;
        await opened.close();

        Future<ProgressSync> device(String name) async {
          final folder = await Directory('${root.path}/$name').create();
          final file = await File('${folder.path}/$name.$format')
              .writeAsBytes(format == 'mobi' ? mobi : epub);
          return ProgressSync(
            [EpubBook(path: file.path, title: name, format: format)],
            [],
            ReaderStateStore(directory: folder),
            VideoHistory(),
            (_) => 'M',
          );
        }

        final a = await device('first'), b = await device('second');
        await a.reader.savePosition(
          key,
          {'v': 1, 'spine': 1, 'node': 1, 'offset': 3, 'href': 'private.xhtml'},
          progress: 0.7,
          path: a.books.single.path,
        );
        await a.reader.recordWordsRead(55);
        final data = await a.snapshot();
        expect(data.keys.single, startsWith('B'));
        expect(data.toString(), isNot(contains('private')));
        expect(await b.merge(data), 1);
        final saved = await b.reader.load();
        expect(saved.started[b.books.single.path], 0.7);
        expect(saved.wordsByDay, isEmpty);
        final position = galley.DocumentPosition.fromJson(
          saved.positions[key]['position'],
        );
        expect(position.spineIndex, 1);
        expect(position.offset, 3);
        expect(
          await b.merge({
            data.keys.single: {
              'position': {'v': 1, 'node': -1, 'offset': 0, 'spine': 0},
              'progress': 1,
            },
          }),
          0,
        );
      },
    );
  }
}
