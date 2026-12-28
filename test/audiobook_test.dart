import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:media_kit/media_kit.dart';
import 'package:poliplay/audiobook_player.dart';
import 'package:poliplay/audiobooks.dart';
import 'package:poliplay/media_scanner.dart';

LibraryMediaFile audio(String path) => LibraryMediaFile(
  path: path,
  name: path.split('/').last,
  kind: MediaScanner.kindFor(path)!,
);

void main() {
  test(
    'M4B, automatic grouping, overrides and resume survive a restart',
    () async {
      final directory = await Directory.systemTemp.createTemp();
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/audiobooks.json');
      final store = Audiobooks();
      await store.load(file);
      final one = audio('Audiobooks/Novel/2.mp3');
      final two = audio('Audiobooks/Novel/10.mp3');
      final single = audio('Other.M4B');
      final song = audio('song.mp3');
      final files = [two, one, single, song];
      final books = store.group(files);
      expect(books.length, 2);
      final novel = books.first;
      expect(novel.files, [one, two]);
      store.remember(novel, 1, 32500);
      store.assign([two, one], 'Reordered', id: novel.id);
      store.assign([single], null);
      store.assign([song], 'Lecture');
      store.rate = 1.75;
      store.back = 5;
      await store.save();
      expect(store.saveError, isNull);
      final restored = Audiobooks();
      await restored.load(file);
      final updated = restored.group(files);
      expect(updated.map((b) => b.title), ['Lecture', 'Reordered']);
      expect(updated.last.files, [two, one]);
      expect(restored.resume(updated.last), (0, 32500));
      expect(restored.resume(updated.first), (0, 0));
      expect(restored.rate, 1.75);
      expect(restored.back, 5);
    },
  );

  test('chapter jumps and skips cross files in source time', () {
    final timeline = Timeline()
      ..append('First', 10000, [])
      ..append('Second', 20000, [
        (start: 0, title: 'A'),
        (start: 4000, title: 'B'),
      ]);
    expect(timeline.chapters.map((c) => c.start), [0, 10000, 14000]);
    expect(timeline.locate(-100), (0, 0));
    expect(timeline.locate(9999), (0, 9999));
    expect(timeline.locate(10000), (1, 0));
    expect(timeline.locate(14000), (1, 4000));
    expect(timeline.locate(32000), (1, 20000));
    expect(timeline.remaining(14000, 2), 8000);
  });

  final sample = Platform.environment['POLIPLAY_TEST_M4B'];
  test('mpv reads embedded chapter timestamps on consecutive opens', () async {
    MediaKit.ensureInitialized();
    final player = Player();
    addTearDown(player.dispose);
    await (player.platform as NativePlayer).setProperty('ao', 'null');
    for (var i = 0; i < 2; i++) {
      expect(await openPart(player, audio(sample!)), closeTo(4000, 100));
      expect(await readChapters(player), [
        (start: 0, title: 'Intro'),
        (start: 2000, title: 'Main'),
      ]);
    }
    await player.setRate(1.5);
    await player.seek(const Duration(seconds: 2));
    await player.play();
    await player.stream.completed
        .firstWhere((done) => done)
        .timeout(const Duration(seconds: 5));
  }, skip: sample == null);
}
