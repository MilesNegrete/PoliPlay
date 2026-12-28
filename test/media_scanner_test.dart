import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:poliplay/media_scanner.dart';

void main() {
  test('classifies mp4 files and video/mp4 MIME types as video', () {
    expect(MediaScanner.kindFor('clip.mp4'), MediaKind.video);
    expect(MediaScanner.kindFor('CLIP.MP4'), MediaKind.video);
    expect(MediaScanner.kindFor('Film.Mp4'), MediaKind.video);
    expect(MediaScanner.kindFor('Movie', 'video/mp4'), MediaKind.video);
    expect(
      MediaScanner.kindFor('Movie', 'video/mp4; codecs="avc1.42E01E"'),
      MediaKind.video,
    );
    expect(MediaScanner.kindFor('Movie', 'application/mp4'), MediaKind.video);
    expect(MediaScanner.kindFor('song.m4a'), MediaKind.music);
    expect(MediaScanner.kindFor('track', 'audio/mp4'), MediaKind.music);
    expect(MediaScanner.kindFor('book.m4b'), MediaKind.audiobook);
    expect(MediaScanner.kindFor('notes.txt'), isNull);
  });

  test('classifies mkv files and Matroska MIME types as video', () {
    expect(MediaScanner.kindFor('episode.mkv'), MediaKind.video);
    expect(MediaScanner.kindFor('EPISODE.MKV'), MediaKind.video);
    expect(MediaScanner.kindFor('Show.Mkv'), MediaKind.video);
    expect(MediaScanner.kindFor('Show', 'video/x-matroska'), MediaKind.video);
    expect(MediaScanner.kindFor('Show', 'video/mkv'), MediaKind.video);
  });

  test(
    'scan finds mp4 and mkv videos and skips AppleDouble sidecars',
    () async {
      final root = await Directory.systemTemp.createTemp('poliplay-mp4-');
      addTearDown(() => root.delete(recursive: true));
      final movies = Directory('${root.path}/Movies')..createSync();
      Directory('${movies.path}/nested').createSync();
      Directory('${root.path}/__MACOSX').createSync();
      File('${movies.path}/Film.MP4').writeAsBytesSync(const [0, 1, 2]);
      File('${movies.path}/nested/clip.mp4').writeAsBytesSync(const [3, 4, 5]);
      File('${movies.path}/episode.mkv').writeAsBytesSync(const [9, 9, 9]);
      File('${movies.path}/._Film.MP4').writeAsBytesSync(const [0]);
      File('${movies.path}/._episode.mkv').writeAsBytesSync(const [0]);
      File('${root.path}/__MACOSX/._hidden.mp4').writeAsBytesSync(const [0]);
      File('${root.path}/song.mp3').writeAsBytesSync(const [6, 7, 8]);
      File('${root.path}/notes.txt').writeAsStringSync('ignore');

      final media = await MediaScanner().scan(root.path);
      expect(media.map((file) => (file.name, file.kind)), [
        ('episode.mkv', MediaKind.video),
        ('Film.MP4', MediaKind.video),
        ('clip.mp4', MediaKind.video),
        ('song.mp3', MediaKind.music),
      ]);
    },
  );
}
